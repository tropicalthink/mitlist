package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"sort"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/middleware"
)

// Who may see and do what: testdata/access.txt has a line for every
// registered route, with what each kind of caller gets there. A new route, or
// one that answers someone else than before, fails until its line is read and
// taken with UPDATE_ACCESS=1.

// tellTale names what of the household an answer carries, by words the seed gave
// to nothing else.
var tellTale = []struct{ kind, word string }{
	{"household", "home sweet home"}, {"names", "AlphaSecretOwner"}, {"names", "AlphaSecretMember"},
	{"list", "AlphaSecret list"}, {"lines", "AlphaSecret oat milk"}, {"lines", "AlphaSecret eggs"}, {"lines", "AlphaSecret leek"}, {"lines", "AlphaSecret bread"},
	{"chore", "AlphaSecret bins"}, {"chore", "AlphaSecret rinse"}, {"chore", "AlphaSecret weekly reset"}, {"chore", "AlphaSecret kitchen area"},
	{"money", "AlphaSecret groceries"}, {"money", "AlphaSecret rent"}, {"money", "AlphaSecret shop"}, {"money", "AlphaSecret trip"}, {"own-money", "AlphaSecret pizza we shared"},
	{"recipe", "AlphaSecret carrot soup"}, {"recipe", "AlphaSecret soup"}, {"private-recipe", "AlphaSecret private stew"}, {"cookbook", "AlphaSecret cookbook"},
	{"meal", "AlphaSecret from sunday"}, {"meal", "AlphaSecret pizza place"}, {"note", "AlphaSecret pinned"},
	{"section", "AlphaSecret top floor"}, {"calendar", "AlphaSecret dentist"}, {"calendar", "AlphaSecret phone"}, {"pantry", "AlphaSecret rice"}, {"pantry", "AlphaSecret market"},
}

type caller struct{ name, token string }

// ownAccount are the routes that end or change the caller's own session.
var ownAccount = regexp.MustCompile(`/auth/(logout|logout-all|change-password|token/refresh|claim-account|guest/convert|me|widget-credential|sign-out-others)$`)

// kindsIn is what body tells of the household; "later" is what was made after
// the leavers left, "ids" names something there without its words.
func (h *household) kindsIn(path string, body []byte) string {
	kinds := map[string]bool{}
	for _, s := range tellTale {
		if bytes.Contains(body, []byte(s.word)) {
			kinds[s.kind] = true
		}
	}
	if bytes.Contains(body, []byte("LaterSecret")) {
		kinds["later"] = true
	}
	if len(kinds) == 0 {
		for _, id := range h.idList() {
			if !strings.Contains(path, id) && bytes.Contains(body, []byte(id)) {
				kinds["ids"] = true
			}
		}
	}
	out := make([]string, 0, len(kinds))
	for k := range kinds {
		out = append(out, k)
	}
	sort.Strings(out)
	return strings.Join(out, ",")
}

// access is what one route answers, by answer: who gets it.
type access map[string][]string

func (a access) line(route string) string {
	answers := make([]string, 0, len(a))
	for answer := range a {
		answers = append(answers, answer)
	}
	// The commonest answer last, as "others".
	sort.Slice(answers, func(i, j int) bool {
		if len(a[answers[i]]) != len(a[answers[j]]) {
			return len(a[answers[i]]) < len(a[answers[j]])
		}
		return answers[i] < answers[j]
	})
	var out []string
	for i, answer := range answers {
		who := strings.Join(a[answer], " ")
		if i == len(answers)-1 {
			who = "others"
		}
		out = append(out, answer+" -> "+who)
	}
	return route + " | " + strings.Join(out, " | ")
}

// people is one of each kind of caller of a's household.
func (s *apiServer) people(t *testing.T, a *household) (reading, leavers []caller) {
	t.Helper()
	const v1 = "/api/v1"
	g := a.ids["group"]
	must := func(method, path string, body any, token string) reply {
		t.Helper()
		r := s.do(method, path, body, token)
		require.Less(t, r.status, 300, "%s %s: %s", method, path, r.body)
		return r
	}
	moveIn := func(name string) (uuid.UUID, string) {
		id, token := s.user(t, name)
		code := must("POST", v1+"/groups/"+g+"/members", map[string]any{"role": "member"}, a.ownerTok).json()["code"]
		must("POST", v1+"/groups/join", map[string]any{"code": code}, token)
		return id, token
	}
	guestly := func(id uuid.UUID) {
		_, err := s.pool.Exec(context.Background(), "UPDATE users SET is_guest = TRUE, guest_last_seen_at = now() - interval '3 hours' WHERE id = $1", id)
		require.NoError(t, err)
	}
	member := func(id uuid.UUID) string { return v1 + "/groups/" + g + "/members/" + id.String() }

	former, formerTok := moveIn("Former")
	must("POST", v1+"/expenses", map[string]any{
		"group_id": g, "payer_id": former.String(), "amount": 3000, "description": "AlphaSecret pizza we shared", "currency": "EUR",
		"date": time.Now().UTC().Format(time.RFC3339), "split_mode": "equal",
		"splits": []map[string]any{{"user_id": former.String()}, {"user_id": a.owner.String()}},
	}, formerTok)
	must("DELETE", member(former), nil, formerTok)
	removed, removedTok := moveIn("Removed")
	must("DELETE", member(removed), nil, a.ownerTok)
	merged, mergedTok := moveIn("Merged")
	guestly(merged)
	_, backTok := moveIn("Back")
	must("POST", member(merged)+"/claim", nil, backTok)
	must("POST", member(merged)+"/claim/confirm", nil, a.ownerTok)
	gone, goneTok := moveIn("Deleted")
	must("DELETE", v1+"/auth/me", nil, goneTok)
	_ = gone
	housemate, housemateTok := moveIn("Guest")
	guestly(housemate)
	elsewhere, elsewhereTok := s.user(t, "Elsewhere")
	guestly(elsewhere)
	_, strangerTok := s.user(t, "Stranger")
	must("POST", v1+"/groups", map[string]any{"name": "Another home", "currency": "EUR"}, strangerTok)

	// What happened after they left.
	list := idOf(t, must("POST", v1+"/lists", map[string]any{"group_id": g, "name": "LaterSecret list", "type": "shopping"}, a.ownerTok), "list")
	must("POST", v1+"/lists/"+a.ids["list"]+"/items", map[string]any{"name": "LaterSecret line"}, a.ownerTok)
	must("POST", v1+"/lists/"+list+"/items", map[string]any{"name": "LaterSecret line"}, a.ownerTok)
	must("POST", v1+"/pinwall/posts", map[string]any{"group_id": g, "content": "LaterSecret note"}, a.ownerTok)
	must("POST", v1+"/recipes", map[string]any{"group_id": g, "visibility": "household", "title": "LaterSecret pie"}, a.ownerTok)
	must("POST", v1+"/expenses", map[string]any{
		"group_id": g, "payer_id": a.owner.String(), "amount": 700, "description": "LaterSecret taxi", "currency": "EUR",
		"date": time.Now().UTC().Format(time.RFC3339), "split_mode": "equal",
		"splits": []map[string]any{{"user_id": a.owner.String()}, {"user_id": a.member.String()}},
	}, a.ownerTok)

	widget, _ := must("POST", v1+"/auth/widget-credential", map[string]any{"device_id": "install-0001"}, a.ownerTok).json()["token"].(string)
	require.NotEmpty(t, widget)
	reading = []caller{{"member", a.ownerTok}, {"guest", housemateTok}, {"widget", widget}}
	leavers = []caller{
		{"former", formerTok}, {"removed", removedTok}, {"merged", mergedTok}, {"deleted", goneTok},
		{"guest-elsewhere", elsewhereTok}, {"stranger", strangerTok}, {"signed-out", ""},
	}
	return reading, leavers
}

// scopeDomains are the scopes a connection can be given, one by one.
var scopeDomains = []string{"groups", "lists", "chores", "calendar", "recipes", "pinwall", "notifications", "groceries", "activity", "attachments", "finance"}

func (s *apiServer) connection(t *testing.T, a *household, scope string) caller {
	t.Helper()
	r := s.do("POST", "/api/v1/auth/integration-credentials", map[string]any{
		"name": "Home Assistant", "group_ids": []string{a.ids["group"]}, "scopes": []string{scope},
	}, a.ownerTok)
	require.Less(t, r.status, 300, "%s: %s", scope, r.body)
	token, _ := r.json()["token"].(string)
	return caller{scope, token}
}

// peek is do for a live stream: it leaves after a moment.
func (s *apiServer) peek(path, token string) reply {
	ctx, cancel := context.WithTimeout(context.Background(), 150*time.Millisecond)
	defer cancel()
	// The stream takes the connection over, so there has to be one.
	server := httptest.NewServer(s.handler)
	defer server.Close()
	req, _ := http.NewRequestWithContext(ctx, "GET", server.URL+path, nil)
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		return reply{0, []byte(err.Error())}
	}
	defer res.Body.Close()
	body, _ := io.ReadAll(res.Body) // up to the moment it leaves
	return reply{res.StatusCode, body}
}

func TestWhoSeesWhat(t *testing.T) {
	s := newAPIServer(t)
	// What other tests left behind would be compared row by row, too.
	_, err := s.pool.Exec(context.Background(), "TRUNCATE users, groups CASCADE")
	require.NoError(t, err)
	// The household lives where it is noon, whatever the hour the test runs
	// at: digests are held at night, and noon has the same date as UTC.
	s.zone = fmt.Sprintf("Etc/GMT%+d", time.Now().UTC().Hour()-12)
	a := s.seed(t, "AlphaSecret")
	// Dinner is tonight.
	_, err = s.pool.Exec(context.Background(), "UPDATE meal_plans SET date = (now() AT TIME ZONE $2)::date WHERE id = $1", a.ids["meal_plan"], s.zone)
	require.NoError(t, err)
	reading, leavers := s.people(t, a)
	readers := append(slices.Clone(reading), leavers...)
	writers := slices.Clone(leavers)
	for _, domain := range scopeDomains {
		readers = append(readers, s.connection(t, a, domain+":read"))
	}
	var scoped []caller
	for _, domain := range scopeDomains {
		if domain == "calendar" || domain == "activity" {
			continue // read only
		}
		scoped = append(scoped, s.connection(t, a, domain+":write"))
	}
	scoped = append(scoped, s.connection(t, a, "read"), reading[2])
	calm := func() {
		for _, id := range []string{a.owner.String(), a.member.String()} {
			middleware.ResetLimit("ratelimit:user:" + id)
		}
	}
	today := time.Now().UTC()
	q := url.Values{
		"group_id": {a.ids["group"]}, "list_id": {a.ids["list"]}, "limit": {"100"}, "date": {today.Format(time.DateOnly)}, "q": {"AlphaSecret"},
		"from": {today.AddDate(0, 0, -30).Format(time.DateOnly)}, "to": {today.AddDate(0, 0, 60).Format(time.DateOnly)},
		"include": {"expense_deleted,settlements,list_item_checked,chore_turns,pinwall_post_created,household,member_away,member_left,entries,external,handoffs,ended"},
	}.Encode()

	snap := s.snapshot(t, a.idList())
	changed := func() string {
		after := s.snapshot(t, a.idList())
		d := diff(snap, after)
		snap = after
		d = slices.DeleteFunc(d, func(row string) bool { return strings.Contains(row, " integration_credentials (") }) // when it was last used
		return strings.Join(d, "\n    ")
	}
	var lines []string
	for _, rt := range s.routes(t) {
		if strings.HasPrefix(rt.pattern, "/internal/debug") || ownAccount.MatchString(rt.pattern) && rt.method != "GET" {
			lines = append(lines, access{"about the caller's own account, or for the server's owner": {"any"}}.line(rt.method+" "+rt.pattern))
			continue
		}
		if rt.method != "GET" && (rt.pattern == "/metrics" || rt.pattern == "/internal/health") {
			continue // registered for every method
		}
		path, _ := a.fill(rt.pattern)
		got := access{}
		if rt.method == "GET" {
			if strings.HasSuffix(rt.pattern, "/events") {
				// A stream opens with the last moments' news: how much of the
				// household's making that is would depend on how long ago it was.
				calm()
				if _, err := s.pool.Exec(context.Background(), "UPDATE sse_events SET created_at = created_at - interval '1 minute'"); err != nil {
					t.Fatal(err)
				}
				snap = s.snapshot(t, a.idList())
			}
			for _, c := range readers {
				calm()
				ask := func(query string) reply {
					if strings.HasSuffix(rt.pattern, "/events") {
						return s.peek(path+query, c.token)
					}
					return s.do("GET", path+query, nil, c.token)
				}
				with, bare := ask("?"+q), ask("")
				kinds := a.kindsIn(path+q, with.body)
				if with.status != bare.status || a.kindsIn(path, bare.body) != kinds {
					kinds = strings.TrimSpace(fmt.Sprintf("%s (unasked %d %s", kinds, bare.status, a.kindsIn(path, bare.body))) + ")"
				}
				answer := strings.TrimSpace(fmt.Sprintf("%d %s", with.status, kinds))
				got[answer] = append(got[answer], c.name)
				if with.status >= 500 && with.status != 503 || bare.status >= 500 && bare.status != 503 {
					t.Errorf("GET %s by %s: %d, %d %s", path, c.name, with.status, bare.status, trunc(with.body))
				}
				if own, ok := strings.CutPrefix(path, "/api/v1"); ok && !strings.HasSuffix(path, "/events") {
					calm()
					// Asked along with others (POST /reads) it is the same question.
					r := s.do("POST", "/api/v1/reads", map[string]any{"reads": []any{map[string]any{"path": own + "?" + q}}}, c.token)
					var gathered struct {
						Answers []struct {
							Status int
							Body   json.RawMessage
						}
					}
					_ = json.Unmarshal(r.body, &gathered)
					switch {
					case r.status == 401 || r.status == 403:
						if among := slices.ContainsFunc(reading, func(p caller) bool { return p.name == c.name }) && with.status == 200 && c.token != "" && r.status == 401; among {
							t.Errorf("GET %s by %s through /reads: %d %s", path, c.name, r.status, trunc(r.body))
						}
					case len(gathered.Answers) != 1:
						t.Errorf("GET %s by %s through /reads: %d %s", path, c.name, r.status, trunc(r.body))
					case gathered.Answers[0].Status != with.status || a.kindsIn(path+q, gathered.Answers[0].Body) != a.kindsIn(path+q, with.body):
						// Some reads are only for themselves: a file, an account's own doors.
						if alone := gathered.Answers[0]; alone.Status != 406 && (alone.Status != 404 && alone.Status != 405 || len(alone.Body) > 0) {
							t.Errorf("GET %s by %s: %d %s, but %d %s through /reads", path, c.name, with.status, trunc(with.body), gathered.Answers[0].Status, trunc(gathered.Answers[0].Body))
						}
					}
				}
				if strings.Contains(kinds, "later") && slices.ContainsFunc(leavers, func(l caller) bool { return l.name == c.name }) {
					t.Errorf("GET %s tells %s what came after they left: %s", path, c.name, trunc(with.body))
				}
			}
			lines = append(lines, got.line("GET "+rt.pattern))
			continue
		}
		body := []byte("{}")
		for _, c := range a.calls {
			if c.method == rt.method && c.path == path && c.body != nil {
				body, _ = json.Marshal(c.body)
			}
		}
		// What is sent names nothing of the household, so what comes back does.
		body = bytes.ReplaceAll(body, []byte("AlphaSecret"), []byte("Sent"))
		for _, c := range writers {
			r := s.do(rt.method, path+"?group_id="+a.ids["group"], body, c.token)
			answer := strings.TrimSpace(fmt.Sprintf("%d %s", r.status, a.kindsIn(path+string(body), r.body)))
			if r.status < 400 {
				if d := changed(); d != "" {
					answer += " and changes it"
					t.Logf("%s %s by %s:\n    %s", rt.method, path, c.name, d)
				}
			}
			got[answer] = append(got[answer], c.name)
			if serverFailed(path, r) {
				t.Errorf("%s %s by %s: %d %s", rt.method, path, c.name, r.status, trunc(r.body))
			}
		}
		if d := changed(); d != "" {
			t.Errorf("%s %s was refused and still changed:\n    %s", rt.method, path, d)
		}
		// A connection's rights end before the route looks at anything, so
		// ids nobody has are enough, and nothing is changed.
		nowhere := &household{ids: map[string]string{"group": a.ids["group"]}}
		none, _ := nowhere.fill(rt.pattern)
		for _, c := range scoped {
			calm()
			r := s.do(rt.method, none, []byte("["), c.token)
			answer := "let through"
			if r.status == 401 || r.status == 403 && bytes.Contains(r.body, []byte("credential")) {
				answer = "no right"
			}
			got[answer] = append(got[answer], c.name)
		}
		snap = s.snapshot(t, a.idList())
		lines = append(lines, got.line(rt.method+" "+rt.pattern))
	}

	file := filepath.Join("testdata", "access.txt")
	if os.Getenv("UPDATE_ACCESS") == "1" {
		require.NoError(t, os.MkdirAll("testdata", 0o755))
		require.NoError(t, os.WriteFile(file, []byte(strings.Join(lines, "\n")+"\n"), 0o600))
		return
	}
	raw, err := os.ReadFile(file)
	require.NoError(t, err)
	taken := strings.Split(strings.TrimSpace(string(raw)), "\n")
	for _, line := range lines {
		if !slices.Contains(taken, line) {
			t.Errorf("not as taken in %s (UPDATE_ACCESS=1 once it is right):\n  %s", file, line)
		}
	}
	for _, line := range taken {
		if !slices.Contains(lines, line) {
			t.Logf("was: %s", line)
		}
	}
}
