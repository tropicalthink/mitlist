package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/safego"
)

// A request starts reading before it is known whether its session stands and
// where its person lives (internal/middleware/session.go). These tests hold
// what must be true all the same: access ended through one server is ended on
// the other from the next request on, whatever the route, and whether or not
// the servers hear of each other.

// twoServers is a server with its database 6 ms away, so that what starts
// early is well ahead of the check, and one beside the database. The first
// hears nothing from the other: its live events are closed.
func twoServers(t *testing.T) (far *speedRig, near *apiServer) {
	t.Helper()
	near = newAPIServer(t)
	dbURL := os.Getenv("TEST_DATABASE_URL")
	if dbURL == "" {
		dbURL = "postgres://mitlist:mitlist@localhost:5432/mitlist_test?sslmode=disable"
	}
	far = newSpeedRig(t, dbURL, 6*time.Millisecond)
	return far, near
}

// send is rig.ask with a key of the caller's.
func (r *speedRig) send(method, path string, body any, token, key string) reply {
	raw, isRaw := body.([]byte)
	if !isRaw && body != nil {
		raw, _ = json.Marshal(body)
	}
	req, err := http.NewRequest(method, r.http.URL+path, bytes.NewReader(raw))
	if err != nil {
		return reply{0, []byte(err.Error())}
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+token)
	if key != "" {
		req.Header.Set("Idempotency-Key", key)
	}
	res, err := r.http.Client().Do(req)
	if err != nil {
		return reply{0, []byte(err.Error())}
	}
	defer res.Body.Close()
	out, _ := io.ReadAll(res.Body)
	return reply{res.StatusCode, out}
}

// tables counts every table's rows, and how many of them were written since
// transaction since.
func (s *apiServer) tables(since string) (all, written map[string]int) {
	ctx := context.Background()
	var names []string
	require.NoError(s.t, s.pool.QueryRow(ctx, "SELECT array_agg(tablename::text) FROM pg_tables WHERE schemaname = 'public'").Scan(&names))
	parts := make([]string, len(names))
	for i, name := range names {
		parts[i] = fmt.Sprintf("SELECT '%[1]s', count(*), count(*) FILTER (WHERE xmin::text::bigint >= %[2]s) FROM %[1]s", name, since)
	}
	rows, err := s.pool.Query(ctx, strings.Join(parts, " UNION ALL "))
	require.NoError(s.t, err)
	defer rows.Close()
	all, written = map[string]int{}, map[string]int{}
	for rows.Next() {
		var name string
		var n, new int
		require.NoError(s.t, rows.Scan(&name, &n, &new))
		all[name] = n
		if new > 0 {
			written[name] = new
		}
	}
	require.NoError(s.t, rows.Err())
	return all, written
}

func (s *apiServer) transaction() (id string) {
	require.NoError(s.t, s.pool.QueryRow(context.Background(), "SELECT pg_current_xact_id()::text").Scan(&id))
	return id
}

func settled(t *testing.T, r *speedRig) {
	t.Helper()
	require.True(t, safego.Wait(context.Background()))
	r.wire.Quiet(r.wire.Delay*2 + 4*time.Millisecond)
}

// openToAll are the routes that ask for no session: an invite code and a
// share token are credentials in themselves, and product events come from
// anyone.
var openToAll = regexp.MustCompile(`^/invites/\{code\}/(preview|card)$|^/shared-recipes/\{token\}$|^/events$|^/auth/(register|login|guest|token/refresh|logout)$`)

// Someone signs out through one server. Every route of the other one refuses
// that session: nothing of the household is in the answer, no row is written,
// no key is claimed and nobody is told anything.
func TestASessionEndedOnOneServerDoesNothingOnTheOther(t *testing.T) {
	far, near := twoServers(t)
	h := far.seed(t, "Ends"+uuid.NewString()[:6])
	far.cnt.SSEHub().Close()

	ended := map[string]string{}
	for tok, who := range map[string]uuid.UUID{h.ownerTok: h.owner, h.memTk: h.member} {
		access, refresh, err := near.cnt.JWT().GenerateTokenPair(who.String(), nil)
		require.NoError(t, err)
		require.Equal(t, 200, far.send("GET", v1+"/lists?group_id="+h.ids["group"], nil, access, "").status, "good until it is ended")
		out := near.do("POST", v1+"/auth/logout", map[string]any{"refresh_token": refresh}, access)
		require.Less(t, out.status, 300, "%s", out.body)
		ended[tok] = access
	}

	n := 0
	for _, c := range far.speedCases(t, h) {
		if openToAll.MatchString(c.route()) {
			continue
		}
		func() {
			defer func() {
				// Some are readied by the case before them, which was refused.
				if why, ok := recover().(notReady); ok {
					t.Logf("%s left out: %s", c.name, why)
				}
			}()
			if c.before != nil {
				c.before()
			}
			token, ok := ended[c.token()]
			if !ok {
				return // of a session of its own, or none
			}
			var body any
			if c.body != nil {
				body = c.body()
			}
			path := c.path()
			keys := []string{""}
			if c.method() != http.MethodGet {
				keys = append(keys, uuid.NewString())
			}
			settled(t, far)
			since := near.transaction()
			before, _ := near.tables(since)
			shopping := far.cnt.SSEHub().Shoppers(h.ids["group"])
			for _, key := range keys {
				middleware.ResetLimit("ratelimit:user:" + h.owner.String())
				middleware.ResetLimit("ratelimit:user:" + h.member.String())
				a := far.send(c.method(), path, body, token, key)
				if a.status != http.StatusUnauthorized {
					t.Errorf("%s with an ended session answers %d %s", c.name, a.status, trunc(a.body))
				}
				if strings.Contains(string(a.body), h.label) {
					t.Errorf("%s with an ended session says %s", c.name, trunc(a.body))
				}
			}
			settled(t, far)
			after, written := near.tables(since)
			// The key was asked for beside the session's check, and is given
			// back (TestAKeyAcrossSessionsAndServers).
			delete(written, "request_idempotency")
			delete(before, "request_idempotency")
			if len(written) > 0 {
				t.Errorf("%s with an ended session wrote %v", c.name, written)
			}
			for table, rows := range before {
				if after[table] != rows {
					t.Errorf("%s with an ended session: %s has %d rows, had %d", c.name, table, after[table], rows)
				}
			}
			require.Len(t, far.cnt.SSEHub().Shoppers(h.ids["group"]), len(shopping), "who is shown shopping after %s", c.name)
			n++
		}()
	}
	require.Greater(t, n, 150, "routes tried")
}

// Someone is removed from a household through one server. The other one, which
// has served them the household a moment before and has not heard of it, shows
// them nothing more of it and takes nothing for it.
func TestSomeoneRemovedOnOneServerIsOutOnTheOther(t *testing.T) {
	far, near := twoServers(t)
	h := far.seed(t, "Gone"+uuid.NewString()[:6])
	far.cnt.SSEHub().Close()
	g, l, item := h.ids["group"], h.ids["list"], ""

	gone, goneTok := near.user(t, "Leaver")
	invite := near.do("POST", v1+"/groups/"+g+"/members", map[string]any{"role": "member"}, h.ownerTok).json()
	code, _ := invite["code"].(string)
	joined := far.send("POST", v1+"/groups/join", map[string]any{"code": code}, goneTok, uuid.NewString())
	require.Equal(t, 200, joined.status, "%s", joined.body)
	made := far.send("POST", v1+"/lists/"+l+"/items", map[string]any{"name": "Milk", "quantity": 1}, goneTok, uuid.NewString())
	require.Equal(t, 201, made.status, "%s", made.body)
	item, _ = made.json()["id"].(string)

	today := time.Now().UTC().Format("2006-01-02")
	tick := map[string]any{"checked": true}
	op := func() any {
		return map[string]any{"ops": []map[string]any{{"method": "PATCH", "path": "/lists/" + l + "/items/" + item, "idempotency_key": uuid.NewString(), "body": tick}}}
	}
	asks := []struct {
		method, path string
		body         func() any
	}{
		{"GET", "/groups/" + g, nil},
		{"GET", "/groups/" + g + "/home?date=" + today, nil},
		{"GET", "/groups/" + g + "/members", nil},
		{"GET", "/lists?group_id=" + g, nil},
		{"GET", "/lists/" + l, nil},
		{"GET", "/lists/" + l + "/items", nil},
		{"GET", "/chores/current?group_id=" + g, nil},
		{"GET", "/calendar?" + thisMonth(g), nil},
		{"GET", "/activity?group_id=" + g, nil},
		{"GET", "/pinwall/posts?group_id=" + g, nil},
		{"GET", "/recipes?group_id=" + g, nil},
		{"GET", "/shopping/trip?group_id=" + g + "&list_id=" + l, nil},
		{"PATCH", "/lists/" + l + "/items/" + item, func() any { return tick }},
		{"POST", "/lists/" + l + "/items", func() any { return map[string]any{"name": "Bread", "quantity": 1} }},
		{"POST", "/lists/ops", op},
		{"POST", "/pinwall/posts", func() any { return map[string]any{"group_id": g, "content": "hello"} }},
		{"POST", "/expenses", func() any {
			return map[string]any{"group_id": g, "payer_id": h.owner, "amount": 900, "currency": "EUR", "description": "Taxi", "split_user_ids": []uuid.UUID{h.owner, gone}}
		}},
	}
	for round, status := range []string{"living there", "removed"} {
		if round == 1 {
			out := near.do("DELETE", v1+"/groups/"+g+"/members/"+gone.String(), nil, h.ownerTok)
			require.Less(t, out.status, 300, "%s", out.body)
		}
		for _, ask := range asks {
			var body any
			key := ""
			if ask.body != nil {
				body, key = ask.body(), uuid.NewString()
			}
			settled(t, far)
			since := near.transaction()
			a := far.send(ask.method, v1+ask.path, body, goneTok, key)
			good := a.status > 0 && a.status < 300
			if ask.path == "/lists/ops" {
				good = strings.Contains(string(a.body), "\"status\":200")
			}
			if round == 0 {
				require.True(t, good, "%s, %s %s answers %d %s", status, ask.method, ask.path, a.status, trunc(a.body))
				continue
			}
			if good || strings.Contains(string(a.body), h.label) {
				t.Errorf("%s, %s %s answers %d %s", status, ask.method, ask.path, a.status, trunc(a.body))
			}
			settled(t, far)
			_, written := near.tables(since)
			// Their own account is still theirs: when they were last here,
			// and the key of a request that was refused.
			delete(written, "users")
			delete(written, "request_idempotency")
			if len(written) > 0 {
				t.Errorf("%s, %s %s wrote %v", status, ask.method, ask.path, written)
			}
		}
	}
}

// A key sent with an ended session is not spent: the person signs in again
// and the app sends the same change with it. And a change the first server
// saved is not made again by the second, which answers as the first did.
func TestAKeyAcrossSessionsAndServers(t *testing.T) {
	far, near := twoServers(t)
	h := far.seed(t, "Key"+uuid.NewString()[:6])
	path, body := v1+"/lists/"+h.ids["list"]+"/items", map[string]any{"name": "Oat milk", "quantity": 2}

	access, refresh, err := near.cnt.JWT().GenerateTokenPair(h.owner.String(), nil)
	require.NoError(t, err)
	near.do("POST", v1+"/auth/logout", map[string]any{"refresh_token": refresh}, access)
	key := uuid.NewString()
	require.Equal(t, http.StatusUnauthorized, far.send("POST", path, body, access, key).status)
	first := far.send("POST", path, body, h.ownerTok, key)
	require.Equal(t, http.StatusCreated, first.status, "%s", first.body)
	settled(t, far)

	other := newSpeedRig(t, near.pool.Config().ConnString(), 0)
	again := other.send("POST", path, body, h.ownerTok, key)
	require.Equal(t, http.StatusCreated, again.status, "%s", again.body)
	require.JSONEq(t, string(first.body), string(again.body))
	var n int
	require.NoError(t, near.pool.QueryRow(context.Background(), "SELECT count(*) FROM list_items WHERE list_id = $1 AND name = 'Oat milk'", h.ids["list"]).Scan(&n))
	require.Equal(t, 1, n)
}
