package main

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// staffroom signs requests as Staffroom's Worker does.
type staffroom struct {
	t     *testing.T
	s     *apiServer
	key   ed25519.PrivateKey
	asker string
}

func newStaffroom(t *testing.T, change func(*config.Config)) *staffroom {
	t.Helper()
	public, private, err := ed25519.GenerateKey(rand.Reader)
	require.NoError(t, err)
	s := newAPIServerWith(t, func(cfg *config.Config) {
		cfg.StaffroomPublicKey = base64.StdEncoding.EncodeToString(public)
		cfg.PublicAPIURL = "https://api.flat.test"
		cfg.MailFromEmail = "noreply@mitlist.me"
		if change != nil {
			change(cfg)
		}
	})
	// A new name each time, as one asker's budgets last a day.
	return &staffroom{t: t, s: s, key: private, asker: "owner-" + uuid.NewString()[:8] + "@studio.test"}
}

// signed is one request with everything an attacker could change.
type signed struct {
	host, method, path, query, body, nonce, asker string
	at                                            time.Time
}

func (f *staffroom) fresh(path string, body any) signed {
	raw, err := json.Marshal(body)
	require.NoError(f.t, err)
	nonce := make([]byte, 24)
	_, _ = rand.Read(nonce)
	return signed{"api.flat.test", "POST", "/api/v1/people" + path, "", string(raw), base64.RawURLEncoding.EncodeToString(nonce), f.asker, time.Now()}
}

// request signs q and then lets change alter what is really sent.
func (f *staffroom) request(q signed, change func(*http.Request)) *http.Request {
	at := strconv.FormatInt(q.at.Unix(), 10)
	sum := sha256.Sum256([]byte(q.body))
	text := strings.Join([]string{"staffroom-people-v1", q.host, q.method, q.path, q.query, hex.EncodeToString(sum[:]), at, q.nonce, q.asker}, "\n")
	target := q.path
	if q.query != "" {
		target += "?" + q.query
	}
	r := httptest.NewRequest(q.method, target, strings.NewReader(q.body))
	r.Header.Set("X-Staffroom-Time", at)
	r.Header.Set("X-Staffroom-Nonce", q.nonce)
	r.Header.Set("X-Staffroom-Asker", q.asker)
	r.Header.Set("X-Staffroom-Signature", base64.RawURLEncoding.EncodeToString(ed25519.Sign(f.key, []byte(text))))
	if change != nil {
		change(r)
	}
	return r
}

func (f *staffroom) send(r *http.Request) *httptest.ResponseRecorder {
	rec := httptest.NewRecorder()
	f.s.handler.ServeHTTP(rec, r)
	return rec
}

func (f *staffroom) ask(path string, body any) (int, map[string]any) {
	f.t.Helper()
	rec := f.send(f.request(f.fresh(path, body), nil))
	require.Equal(f.t, "no-store", rec.Header().Get("Cache-Control"), "nothing about people is kept on the way")
	var out map[string]any
	require.NoError(f.t, json.Unmarshal(rec.Body.Bytes(), &out), rec.Body.String())
	return rec.Code, out
}

func (f *staffroom) ok(path string, body any) map[string]any {
	f.t.Helper()
	code, out := f.ask(path, body)
	require.Equal(f.t, http.StatusOK, code, "%v", out)
	return out
}

// act asks twice.
func (f *staffroom) act(id uuid.UUID, action, why string) map[string]any {
	f.t.Helper()
	first := f.ok("/act", map[string]any{"id": id, "action": action})
	require.Equal(f.t, false, first["done"])
	require.NotEmpty(f.t, first["says"])
	return f.ok("/act", map[string]any{"id": id, "action": action, "why": why, "confirm": first["confirm"]})
}

func (f *staffroom) exec(sql string, args ...any) {
	f.t.Helper()
	_, err := f.s.pool.Exec(context.Background(), sql, args...)
	require.NoError(f.t, err)
}

func (f *staffroom) count(sql string, args ...any) (n int) {
	f.t.Helper()
	require.NoError(f.t, f.s.pool.QueryRow(context.Background(), sql, args...).Scan(&n))
	return n
}

// A server that has not switched this on does not have it: the same answer
// as for a page that was never there.
func TestPeopleRoutesAreNotThereUnlessSwitchedOn(t *testing.T) {
	f := newStaffroom(t, func(cfg *config.Config) { cfg.StaffroomPublicKey = "" })
	for _, path := range []string{"/overview", "/list", "/person", "/label", "/act"} {
		rec := f.send(f.request(f.fresh(path, map[string]any{}), nil))
		never := f.send(httptest.NewRequest("POST", "/api/v1/never-was", nil))
		require.Equal(t, http.StatusNotFound, rec.Code, path)
		require.Equal(t, never.Body.String(), rec.Body.String())
	}
}

func TestPeopleDoorRefuses(t *testing.T) {
	f := newStaffroom(t, nil)
	_, session := f.s.user(t, "Member")
	_, otherKey, err := ed25519.GenerateKey(rand.Reader)
	require.NoError(t, err)

	attacks := map[string]func() *http.Request{
		"unsigned": func() *http.Request {
			return httptest.NewRequest("POST", "/api/v1/people/overview", strings.NewReader("{}"))
		},
		"a member's session": func() *http.Request {
			r := httptest.NewRequest("POST", "/api/v1/people/overview", strings.NewReader("{}"))
			r.Header.Set("Authorization", "Bearer "+session)
			return r
		},
		"an integration credential": func() *http.Request {
			r := httptest.NewRequest("POST", "/api/v1/people/overview", strings.NewReader("{}"))
			r.Header.Set("Authorization", "Bearer mlt_int_abcdefabcdefabcdefabcdef")
			return r
		},
		"another key": func() *http.Request {
			g := *f
			g.key = otherKey
			return g.request(g.fresh("/overview", struct{}{}), nil)
		},
		"signed for another server": func() *http.Request {
			q := f.fresh("/overview", struct{}{})
			q.host = "staging.flat.test"
			return f.request(q, nil)
		},
		"too old": func() *http.Request {
			q := f.fresh("/overview", struct{}{})
			q.at = q.at.Add(-2 * time.Minute)
			return f.request(q, nil)
		},
		"from the future": func() *http.Request {
			q := f.fresh("/overview", struct{}{})
			q.at = q.at.Add(2 * time.Minute)
			return f.request(q, nil)
		},
		"a newer time than signed": func() *http.Request {
			q := f.fresh("/overview", struct{}{})
			q.at = q.at.Add(-2 * time.Minute)
			return f.request(q, func(r *http.Request) {
				r.Header.Set("X-Staffroom-Time", strconv.FormatInt(time.Now().Unix(), 10))
			})
		},
		"another path": func() *http.Request {
			return f.request(f.fresh("/overview", struct{}{}), func(r *http.Request) {
				r.URL.Path, r.RequestURI = "/api/v1/people/list", "/api/v1/people/list"
			})
		},
		"another body": func() *http.Request {
			return f.request(f.fresh("/list", map[string]any{"page": 0}), func(r *http.Request) {
				body := []byte(`{"page":3}`)
				r.Body, r.ContentLength = http.NoBody, int64(len(body))
				r.Body = httptest.NewRequest("POST", "/", bytes.NewReader(body)).Body
			})
		},
		"a query nobody signed": func() *http.Request {
			return f.request(f.fresh("/overview", struct{}{}), func(r *http.Request) { r.URL.RawQuery = "all=1" })
		},
		"another asker": func() *http.Request {
			return f.request(f.fresh("/overview", struct{}{}), func(r *http.Request) {
				r.Header.Set("X-Staffroom-Asker", "somebody@else.test")
			})
		},
		"nobody asks": func() *http.Request {
			q := f.fresh("/overview", struct{}{})
			q.asker = ""
			return f.request(q, nil)
		},
		"a short one-time number": func() *http.Request {
			q := f.fresh("/overview", struct{}{})
			q.nonce = "1"
			return f.request(q, nil)
		},
		"a huge body": func() *http.Request {
			return f.request(f.fresh("/list", map[string]any{"search": strings.Repeat("a", 9000)}), nil)
		},
		"a signature cut short": func() *http.Request {
			return f.request(f.fresh("/overview", struct{}{}), func(r *http.Request) {
				r.Header.Set("X-Staffroom-Signature", r.Header.Get("X-Staffroom-Signature")[:40])
			})
		},
	}
	for name, attack := range attacks {
		t.Run(name, func(t *testing.T) {
			rec := f.send(attack())
			require.Equal(t, http.StatusUnauthorized, rec.Code, rec.Body.String())
			require.JSONEq(t, `{"error":"unauthorized"}`, rec.Body.String(), "every refusal reads the same")
		})
	}

	t.Run("sent again, to either server", func(t *testing.T) {
		q := f.fresh("/overview", struct{}{})
		require.Equal(t, http.StatusOK, f.send(f.request(q, nil)).Code)
		require.Equal(t, http.StatusUnauthorized, f.send(f.request(q, nil)).Code)
		public := base64.StdEncoding.EncodeToString(f.key.Public().(ed25519.PublicKey))
		other := newStaffroom(t, func(cfg *config.Config) { cfg.StaffroomPublicKey = public })
		require.Equal(t, http.StatusUnauthorized, other.send(f.request(q, nil)).Code)
		require.Equal(t, http.StatusOK, other.send(f.request(f.fresh("/overview", struct{}{}), nil)).Code, "the second server takes the same key")
	})
	t.Run("another method", func(t *testing.T) {
		q := f.fresh("/overview", struct{}{})
		q.method = "GET"
		require.NotEqual(t, http.StatusOK, f.send(f.request(q, nil)).Code)
	})
	t.Run("a new key beside the old", func(t *testing.T) {
		old := base64.StdEncoding.EncodeToString(f.key.Public().(ed25519.PublicKey))
		g := newStaffroom(t, nil)
		both := base64.RawURLEncoding.EncodeToString(g.key.Public().(ed25519.PublicKey)) + ", " + old
		h := newStaffroom(t, func(cfg *config.Config) { cfg.StaffroomPublicKey = both })
		h.key = f.key
		h.ok("/overview", struct{}{})
		h.key = g.key
		h.ok("/overview", struct{}{})
	})
}

func TestPeopleListAndPerson(t *testing.T) {
	f := newStaffroom(t, nil)
	mark := uuid.NewString()[:8]
	secret := "Secret-" + mark // written into everything a household can name

	anna, _ := f.s.user(t, "Anna"+mark)
	ben, _ := f.s.user(t, "Ben"+mark)
	f.exec(`UPDATE users SET email = 'anna.' || $2 || '@posteo.test-mail.de', created_at = now() - interval '40 days', language = 'de', time_zone = 'Europe/Berlin', last_name = $3 WHERE id = $1`, anna, mark, secret)
	f.exec(`UPDATE users SET email = 'ben.' || $2 || '@posteo.test-mail.de', created_at = now() - interval '39 days' WHERE id = $1`, ben, mark)
	var home, list uuid.UUID
	ctx := context.Background()
	require.NoError(t, f.s.pool.QueryRow(ctx, `INSERT INTO groups (name, created_by) VALUES ($1, $2) RETURNING id`, secret, anna).Scan(&home))
	f.exec(`INSERT INTO group_memberships (group_id, user_id, role, joined_at) VALUES ($1, $2, 'admin', now() - interval '40 days'), ($1, $3, 'member', now() - interval '39 days')`, home, anna, ben)
	require.NoError(t, f.s.pool.QueryRow(ctx, `INSERT INTO lists (group_id, name, type) VALUES ($1, $2, 'shopping') RETURNING id`, home, secret).Scan(&list))
	f.exec(`INSERT INTO list_items (list_id, name, added_by) SELECT $1, $3, $2 FROM generate_series(1, 12)`, list, anna, secret)
	f.exec(`INSERT INTO pinwall_posts (group_id, user_id, content) VALUES ($1, $2, $3)`, home, anna, secret)
	f.exec(`INSERT INTO auth_sessions (jti, family_id, user_id, roles, created_at, expires_at) SELECT gen_random_uuid()::text, gen_random_uuid(), $1, '[]', now() - n * interval '3 days', now() + interval '10 days' FROM generate_series(0, 9) n`, anna)
	f.exec(`INSERT INTO device_tokens (user_id, platform, token) VALUES ($1, 'android', $2)`, anna, secret)

	l := f.ok("/list", map[string]any{"search": "ANNA." + mark})
	require.EqualValues(t, 1, l["total"])
	row := l["rows"].([]any)[0].(map[string]any)
	require.Equal(t, anna.String(), row["id"])
	require.Equal(t, "real", row["is"])
	require.EqualValues(t, 2, row["home"])

	// A percent sign is a character of an address, not "anything".
	require.EqualValues(t, 0, f.ok("/list", map[string]any{"search": "%%%"})["total"])
	for name, ask := range map[string]map[string]any{
		"two letters":    {"search": "an"},
		"page 21":        {"page": 20},
		"a minus page":   {"page": -1},
		"unknown filter": {"home": "castle"},
		"unknown field":  {"everybody": true},
	} {
		code, _ := f.ask("/list", ask)
		require.Equal(t, http.StatusBadRequest, code, name)
	}

	code, _ := f.ask("/person", map[string]any{"id": anna})
	require.Equal(t, http.StatusBadRequest, code, "nobody is looked at without saying why")
	p := f.ok("/person", map[string]any{"id": anna, "why": "asked for help"})
	require.Equal(t, "de", p["language"])
	require.Equal(t, []any{"android"}, p["platforms"])
	require.Equal(t, []any{2.0}, p["homes"])
	verdict := p["verdict"].(map[string]any)
	require.Equal(t, "real", verdict["is"])
	require.Contains(t, fmt.Sprint(verdict["reasons"]), "Used it on 10 different days")
	require.Contains(t, fmt.Sprint(verdict["reasons"]), "Lives with one other person")

	// Nothing a household wrote, no name, token or id of theirs.
	whole, err := json.Marshal([]any{l, p, f.ok("/overview", struct{}{})})
	require.NoError(t, err)
	for _, never := range []string{secret, "Anna" + mark, home.String(), list.String(), ben.String(), "password", "token"} {
		require.NotContains(t, string(whole), never)
	}

	// Who looked, and why, is written down here and shown to who looks next.
	require.Equal(t, 1, f.count(`SELECT count(*) FROM people_log WHERE person_id = $1 AND action = 'look' AND asker = $2 AND why = 'asked for help'`, anna, f.asker))
	require.Equal(t, "look", p["log"].([]any)[0].(map[string]any)["action"])
	require.Zero(t, f.count(`SELECT count(*) FROM people_log WHERE why ILIKE '%' || $1 || '%' OR outcome ILIKE '%' || $1 || '%'`, "anna."+mark), "the log holds no address")

	code, _ = f.ask("/person", map[string]any{"id": uuid.New(), "why": "nobody there"})
	require.Equal(t, http.StatusNotFound, code)
}

func TestPeopleLabel(t *testing.T) {
	f := newStaffroom(t, nil)
	id, token := f.s.user(t, "Carl")
	f.ok("/label", map[string]any{"id": id, "is": "ours", "note": "the tablet in the kitchen"})
	p := f.ok("/person", map[string]any{"id": id, "why": "checking"})
	require.Equal(t, "ours", p["is"])
	require.Equal(t, true, p["by_hand"])
	require.Equal(t, "the tablet in the kitchen", p["label"].(map[string]any)["note"])

	// It is theirs to read: the export has the note and the visit, not who.
	export := string(f.s.do("GET", "/api/v1/auth/me/export", nil, token).body)
	require.Contains(t, export, "the tablet in the kitchen")
	require.Contains(t, export, "team_visits")
	require.NotContains(t, export, f.asker)

	code, _ := f.ask("/label", map[string]any{"id": id, "is": "annoying"})
	require.Equal(t, http.StatusBadRequest, code)
	f.ok("/label", map[string]any{"id": id, "is": ""})
	require.Equal(t, false, f.ok("/person", map[string]any{"id": id, "why": "checking"})["by_hand"])

	// It goes with the account, by the person's own hand too.
	f.ok("/label", map[string]any{"id": id, "is": "spam", "note": "names them"})
	require.Less(t, f.s.do("DELETE", "/api/v1/auth/me", nil, token).status, 300)
	require.Zero(t, f.count(`SELECT count(*) FROM people_labels WHERE user_id = $1`, id))
	require.Zero(t, f.count(`SELECT count(*) FROM people_log WHERE person_id = $1 AND why <> ''`, id))
}

func TestPeopleActionsAreAskedTwice(t *testing.T) {
	f := newStaffroom(t, nil)
	id, token := f.s.user(t, "Dora")
	other, _ := f.s.user(t, "Emil")

	first := f.ok("/act", map[string]any{"id": id, "action": "sign_out"})
	require.Less(t, f.s.do("GET", "/api/v1/auth/me", nil, token).status, 300, "asking once does nothing")

	code, out := f.ask("/act", map[string]any{"id": id, "action": "sign_out", "confirm": first["confirm"]})
	require.Equal(t, http.StatusBadRequest, code, "no reason: %v", out)
	for name, bad := range map[string]map[string]any{
		"for another action": {"id": id, "action": "delete", "why": "because", "confirm": first["confirm"]},
		"for another person": {"id": other, "action": "sign_out", "why": "because", "confirm": first["confirm"]},
		"made up":            {"id": id, "action": "sign_out", "why": "because", "confirm": "99999999999.abc"},
	} {
		code, out := f.ask("/act", bad)
		require.Equal(t, http.StatusConflict, code, name)
		require.Equal(t, "confirm_again", out["reason"], name)
	}
	g := *f
	g.asker = "somebody-else@studio.test"
	code, _ = g.ask("/act", map[string]any{"id": id, "action": "sign_out", "why": "because", "confirm": first["confirm"]})
	require.Equal(t, http.StatusConflict, code, "one person's yes is not another's")

	require.Equal(t, true, f.ok("/act", map[string]any{"id": id, "action": "sign_out", "why": "lost their phone", "confirm": first["confirm"]})["done"])
	require.Equal(t, http.StatusUnauthorized, f.s.do("GET", "/api/v1/auth/me", nil, token).status)
	require.Equal(t, 1, f.count(`SELECT count(*) FROM people_log WHERE person_id = $1 AND action = 'sign_out' AND why = 'lost their phone' AND outcome = 'done' AND asker = $2`, id, f.asker))

	code, _ = f.ask("/act", map[string]any{"id": id, "action": "read_lists"})
	require.Equal(t, http.StatusBadRequest, code)
}

func TestPeopleSwitchOffAndOn(t *testing.T) {
	f := newStaffroom(t, nil)
	ctx := context.Background()
	id, token := f.s.user(t, "Finn")
	f.exec(`INSERT INTO device_tokens (user_id, platform, token) VALUES ($1, 'ios', $2)`, id, uuid.NewString())
	var home uuid.UUID
	require.NoError(t, f.s.pool.QueryRow(ctx, `INSERT INTO groups (name, created_by) VALUES ('Flat', $1) RETURNING id`, id).Scan(&home))
	f.exec(`INSERT INTO group_memberships (group_id, user_id, role) VALUES ($1, $2, 'admin')`, home, id)

	f.act(id, "switch_off", "looks like abuse")
	require.Equal(t, http.StatusUnauthorized, f.s.do("GET", "/api/v1/auth/me", nil, token).status)
	require.Zero(t, f.count(`SELECT count(*) FROM device_tokens WHERE user_id = $1`, id), "no notification reaches them")
	mails, err := f.s.cnt.GroupRepo().ListMemberEmailsByGroup(ctx, home)
	require.NoError(t, err)
	require.Empty(t, mails, "no mail either")
	require.Equal(t, 1, f.count(`SELECT count(*) FROM group_memberships WHERE user_id = $1 AND left_at IS NULL`, id), "the household keeps them")
	require.Equal(t, "off", f.ok("/person", map[string]any{"id": id, "why": "checking"})["state"])

	f.act(id, "switch_on", "was a mistake")
	access, _, err := f.s.cnt.JWT().GenerateTokenPair(id.String(), nil)
	require.NoError(t, err)
	require.Less(t, f.s.do("GET", "/api/v1/auth/me", nil, access).status, 300)

	// A guest has nothing but their session, so it must live through it.
	guest := f.s.do("POST", "/api/v1/auth/guest", map[string]any{}, "").json()
	guestID := uuid.MustParse(guest["user"].(map[string]any)["id"].(string))
	refresh := func() reply {
		return f.s.do("POST", "/api/v1/auth/token/refresh", map[string]any{"refresh_token": guest["refresh_token"]}, "")
	}
	person := f.ok("/person", map[string]any{"id": guestID, "why": "checking"})
	require.NotContains(t, person["can"], "sign_out", "a guest signed out never gets back in")
	f.act(guestID, "switch_off", "looks like abuse")
	require.Equal(t, http.StatusUnauthorized, f.s.do("GET", "/api/v1/auth/me", nil, guest["access_token"].(string)).status)
	for range 3 {
		// 400, 401 and 403 would have the app drop the session for good.
		require.Equal(t, http.StatusLocked, refresh().status)
	}
	require.Equal(t, 1, f.count(`SELECT count(*) FROM users WHERE id = $1 AND NOT is_active`, guestID), "coming back does not switch them on")
	f.act(guestID, "switch_on", "was a mistake")
	require.Equal(t, http.StatusOK, refresh().status)
}

// A guest switched off has no date to be retired by; they go when they would
// have gone anyway.
func TestSwitchedOffGuestIsRetiredInTheEnd(t *testing.T) {
	f := newStaffroom(t, nil)
	guest := func(seen string) uuid.UUID {
		r := f.s.do("POST", "/api/v1/auth/guest", map[string]any{}, "").json()
		id := uuid.MustParse(r["user"].(map[string]any)["id"].(string))
		f.act(id, "switch_off", "looks like abuse")
		f.exec(`UPDATE users SET guest_last_seen_at = now() - $2::interval, created_at = now() - interval '300 days' WHERE id = $1`, id, seen)
		return id
	}
	old, recent := guest("211 days"), guest("209 days")
	jobs.NewGuestCleanup(f.s.pool, logger.New("test", logger.WithLevel("error"))).Run()
	require.Equal(t, 1, f.count(`SELECT count(*) FROM users WHERE id = $1 AND deleted_at IS NOT NULL`, old))
	require.Equal(t, 0, f.count(`SELECT count(*) FROM users WHERE id = $1 AND deleted_at IS NOT NULL`, recent))
}

func TestPeopleDeleteIsTheirOwnDelete(t *testing.T) {
	f := newStaffroom(t, nil)
	ctx := context.Background()
	// The same life twice, one ended by the person and one by us.
	life := func(name string) (id, home uuid.UUID, token string) {
		id, token = f.s.user(t, name)
		mate, _ := f.s.user(t, name+"Mate")
		require.NoError(t, f.s.pool.QueryRow(ctx, `INSERT INTO groups (name, created_by) VALUES ('Flat', $1) RETURNING id`, id).Scan(&home))
		f.exec(`INSERT INTO group_memberships (group_id, user_id, role) VALUES ($1, $2, 'admin'), ($1, $3, 'member')`, home, id, mate)
		var list uuid.UUID
		require.NoError(t, f.s.pool.QueryRow(ctx, `INSERT INTO lists (group_id, name, type) VALUES ($1, 'Groceries', 'shopping') RETURNING id`, home).Scan(&list))
		f.exec(`INSERT INTO list_items (list_id, name, added_by) VALUES ($1, 'Milk', $2)`, list, id)
		f.exec(`INSERT INTO oauth_accounts (user_id, provider, provider_user_id) VALUES ($1, 'google', $2)`, id, uuid.NewString())
		return id, home, token
	}
	after := func(id, home uuid.UUID) string {
		var out string
		require.NoError(t, f.s.pool.QueryRow(ctx, `
			SELECT concat_ws(' ', replace(email, id::text, 'ID'), first_name, is_active, deleted_at IS NOT NULL,
				(SELECT count(*) FROM oauth_accounts WHERE user_id = u.id),
				(SELECT count(*) FROM auth_sessions WHERE user_id = u.id),
				(SELECT count(*) FROM group_memberships WHERE user_id = u.id AND left_at IS NULL),
				(SELECT count(*) FROM list_items i JOIN lists l ON l.id = i.list_id WHERE l.group_id = $2))
			FROM users u WHERE id = $1`, id, home).Scan(&out))
		return out
	}
	own, ownHome, token := life("Gina")
	require.Less(t, f.s.do("DELETE", "/api/v1/auth/me", nil, token).status, 300)
	ours, oursHome, _ := life("Hugo")
	first := f.ok("/act", map[string]any{"id": ours, "action": "delete"})
	require.Contains(t, fmt.Sprint(first["says"]), "one shared household")
	f.act(ours, "delete", "they asked us by mail")
	require.Equal(t, after(own, ownHome), after(ours, oursHome))
	require.Equal(t, 1, f.count(`SELECT count(*) FROM people_log WHERE person_id = $1 AND action = 'delete' AND why = 'they asked us by mail' AND outcome = 'done'`, ours))
	code, _ := f.ask("/person", map[string]any{"id": ours, "why": "checking"})
	require.Equal(t, http.StatusNotFound, code)

	// Someone switched off can still be deleted.
	off, _, _ := life("Ines")
	f.act(off, "switch_off", "abuse")
	f.act(off, "delete", "abuse")
}

func TestPeopleResendCode(t *testing.T) {
	f := newStaffroom(t, func(cfg *config.Config) { cfg.SMTPHost, cfg.SMTPPort = "127.0.0.1", 1 })
	claim := uuid.New()
	email := "waiting-" + claim.String()[:8] + "@posteo.de"
	f.exec(`INSERT INTO email_verification_tokens (id, email, password_hash, token_hash, expires_at) VALUES ($1, $2, 'x', $3, now() - interval '1 hour')`, claim, email, "old-"+claim.String())

	l := f.ok("/list", map[string]any{"kind": "waiting", "search": email})
	require.EqualValues(t, 1, l["total"])
	p := f.ok("/person", map[string]any{"id": claim, "why": "asked for help"})
	require.Equal(t, []any{"resend_code"}, p["can"], "there is no account to do anything else to")
	f.act(claim, "resend_code", "never got the mail")
	require.Equal(t, 1, f.count(`SELECT count(*) FROM letters WHERE subject_id = $1 AND kind = 'resend' AND state = 'waiting'`, claim))
	f.s.cnt.Letters().Deliver(t.Context())
	require.Equal(t, 1, f.count(`SELECT count(*) FROM email_verification_tokens WHERE id = $1 AND expires_at > now() AND token_hash NOT LIKE 'old-%'`, claim))

	// A server without email offers no code it cannot send.
	g := newStaffroom(t, nil)
	require.Empty(t, g.ok("/person", map[string]any{"id": claim, "why": "asked for help"})["can"])
}

func TestPeopleAreNotCopiedOut(t *testing.T) {
	f := newStaffroom(t, nil)
	refused := 0
	for range 100 {
		if code, _ := f.ask("/overview", struct{}{}); code == http.StatusTooManyRequests {
			refused++
		}
	}
	require.Equal(t, 10, refused, "ninety a minute is more than any page needs")
}
