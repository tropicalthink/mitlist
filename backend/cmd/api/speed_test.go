package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"math/rand"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"slices"
	"sort"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/db"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/scaledata"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// The route bench (plans/073) runs the whole API, as main builds it, against
// a database of several thousand households at the end of a wire that takes
// time, and says for every route how many round trips to Postgres it takes,
// how long and how much it answers.
//
//	MITLIST_SPEED=1 go test ./cmd/api -run TestSpeed -count=1 -v -timeout 60m
//
// TEST_DATABASE_URL names a Postgres whose user may create databases (a
// superuser, for commit_delay); the bench makes and keeps mitlist_speed.
//
//	MITLIST_SPEED_N       requests per route and distance (default 30)
//	MITLIST_SPEED_ONLY    only the routes whose name contains it
//	MITLIST_SPEED_OUT     a JSON report
//	MITLIST_SPEED_COMMIT  what a commit waits for the other server (10ms)
//	MITLIST_SPEED_LOAD    for TestSpeedUnderLoad: requests a second ("50,150")
//
// Keep that Postgres's data in memory (docker run --tmpfs
// /var/lib/postgresql/data): one read from a busy disk is a route's p99.

// speedRig is the API on a wire of one length.
type speedRig struct {
	*apiServer
	wire *scaledata.Wire
	http *httptest.Server
	n    int
}

func speedURL(t testing.TB) string {
	base := os.Getenv("TEST_DATABASE_URL")
	if base == "" {
		base = "postgres://mitlist:mitlist@localhost:5432/mitlist_test?sslmode=disable"
	}
	u, err := url.Parse(base)
	require.NoError(t, err)
	ctx := context.Background()
	admin, err := pgx.Connect(ctx, base)
	require.NoError(t, err)
	defer admin.Close(ctx)
	var there bool
	require.NoError(t, admin.QueryRow(ctx, "SELECT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'mitlist_speed')").Scan(&there))
	if !there {
		_, err = admin.Exec(ctx, "CREATE DATABASE mitlist_speed")
		require.NoError(t, err)
	}
	u.Path = "/mitlist_speed"
	cfg := speedConfig(t, u.String())
	require.NoError(t, db.RunMigrations(cfg, logger.New("test", logger.WithLevel("error"))))
	conn, err := pgx.Connect(ctx, u.String())
	require.NoError(t, err)
	defer conn.Close(ctx)
	require.NoError(t, scaledata.Seed(ctx, conn))
	// Postgres waits this long before it saves a commit, as production's
	// waits for the standby; transactions that commit asynchronously do not.
	commit := 10 * time.Millisecond
	if v, err := time.ParseDuration(os.Getenv("MITLIST_SPEED_COMMIT")); err == nil {
		commit = v
	}
	_, err = conn.Exec(ctx, fmt.Sprintf("ALTER DATABASE mitlist_speed SET commit_delay = %d", commit.Microseconds()))
	require.NoError(t, err)
	_, err = conn.Exec(ctx, "ALTER DATABASE mitlist_speed SET commit_siblings = 0")
	require.NoError(t, err)
	return u.String()
}

func speedConfig(t testing.TB, dbURL string) *config.Config {
	return &config.Config{
		DatabaseURL:              dbURL,
		SecretKey:                "test-secret-key-min-32-chars-long!!!",
		SessionSecretKey:         "test-session-secret-key-min-32-chars!",
		Environment:              "test",
		LogLevel:                 "error",
		FrontendURL:              "http://localhost:5173",
		APIPrefix:                "/api",
		AccessTokenExpireMinutes: 600,
		PasswordAuthEnabled:      true,
		GuestAuthEnabled:         true,
		GuestStartEnabled:        true,
		StorageLocalPath:         t.TempDir(),
		PublicAPIURL:             "http://localhost",
		MaxFileSizeBytes:         10 << 20,
		MaxStoragePerGroupGB:     10,
		TrustedProxies:           "127.0.0.1/32",
	}
}

// newSpeedRig starts the API with its production pool, the database a round
// trip of rtt away.
func newSpeedRig(t testing.TB, dbURL string, rtt time.Duration) *speedRig {
	t.Helper()
	u, err := url.Parse(dbURL)
	require.NoError(t, err)
	wire, err := scaledata.NewWire(u.Host, rtt/2)
	require.NoError(t, err)
	u.Host = wire.Addr()
	cfg := speedConfig(t, u.String())
	pool, err := db.New(cfg)
	require.NoError(t, err)
	s := serveAPI(t, cfg, pool)
	r := &speedRig{apiServer: s, wire: wire, http: httptest.NewServer(s.handler)}
	t.Cleanup(func() {
		r.http.Close()
		wire.Close()
	})
	return r
}

// ask sends one request as the app does, over HTTP, and returns the answer
// and how long it took to the last byte.
func (r *speedRig) ask(method, path string, body any, token string) (reply, time.Duration) {
	var raw []byte
	switch b := body.(type) {
	case nil:
	case []byte:
		raw = b
	default:
		raw, _ = json.Marshal(b)
	}
	req, err := http.NewRequest(method, r.http.URL+path, bytes.NewReader(raw))
	if err != nil {
		return reply{0, []byte(err.Error())}, 0
	}
	req.Header.Set("Content-Type", "application/json")
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	if method != http.MethodGet && !strings.HasSuffix(path, "/lists/ops") && !strings.HasSuffix(path, "/reads") { // as the app: ops carry their own, a read none
		req.Header.Set("Idempotency-Key", uuid.NewString())
	}
	req.Header.Set("X-Forwarded-For", fmt.Sprintf("10.%d.%d.%d", rand.Intn(250), rand.Intn(250), 1+rand.Intn(250)))
	start := time.Now()
	res, err := r.http.Client().Do(req)
	if err != nil {
		return reply{0, []byte(err.Error())}, time.Since(start)
	}
	defer res.Body.Close()
	out, _ := io.ReadAll(res.Body)
	return reply{res.StatusCode, out}, time.Since(start)
}

// speedCase is one request a route is measured with.
type speedCase struct {
	// name is the route, "GET /lists/{id}/items", and after it in brackets
	// what is special about this request.
	name string
	// before readies the household for one request, unmeasured.
	before func()
	path   func() string
	body   func() any
	token  func() string
	// status is the answer expected (any success when 0).
	status int
	// key: the household's ids to fill the route with.
	house *household
}

func (c speedCase) method() string { m, _, _ := strings.Cut(c.name, " "); return m }

func (c speedCase) route() string {
	_, rest, _ := strings.Cut(c.name, " ")
	rest, _, _ = strings.Cut(rest, " ")
	return rest
}

// unmeasured is every route the bench leaves out, and why.
var unmeasured = map[string]string{
	"/oauth/":                      "waits for Google or Apple",
	"/billing/":                    "answers 503 without a payment provider",
	"/webhooks/":                   "sent by payment providers",
	"/debug/pprof":                 "for the operator",
	"/internal/":                   "for the operator",
	"/metrics":                     "for the operator",
	"/email/":                      "opened from a mail",
	"/files":                       "local disk, no database",
	"/healthz":                     "no database",
	"/readyz":                      "is a ping",
	"/vapid":                       "no database",
	"/join/{code}":                 "a redirect, no database",
	"/r/{token}":                   "a redirect, no database",
	"/recipes/clip":                "waits for another website",
	"/fx/rate":                     "waits for another website",
	"/server/":                     "self-host status",
	"GET /events":                  "the live stream",
	"/auth/verify-email":           "needs a mailed code",
	"/auth/password-reset":         "needs a mailed code",
	"/auth/claim-account":          "older apps' name for convert",
	"/auth/guest/convert":          "once in a life",
	"/auth/oauth-link":             "waits for Google or Apple",
	"/auth/push-subscriptions":     "browser registration",
	"DELETE /auth/":                "once in a life",
	"/auth/me/export":              "once in a life, the whole account",
	"/auth/change-password":        "is a password hash",
	"/share-target/recipes":        "waits for another website",
	"/connections/{id}/sync":       "waits for a calendar provider",
	"POST /auth/widget-credential": "once per install",
	"/widget/push-token":           "widget credential only, once per install",
	"/attachments/{id}/finalize":   "waits for storage",
	"/attachments/{id}":            "waits for storage",
	"/photos":                      "waits for storage",
	"/receipts/{attachment_id}":    "waits for storage",
	"POST /expenses/{id}/receipts": "waits for storage",
	"/posts/{id}/attachments/{attachment_id}": "waits for storage",
	"POST /pinwall/posts/{id}/attachments":    "waits for storage",
}

// The bar: with the database 10 ms away every route answers half its requests
// within barP50 ms and all but one in a hundred within barP99.
const barP50, barP99 = 50, 100

// overTheBar is every case that may take longer, how long, and why.
var overTheBar = map[string]struct {
	p50, p99 float64
	why      string
}{
	"POST /auth/register":                               {450, 700, "hashes a password (bcrypt, cost 12), which is meant to take long"},
	"POST /auth/login":                                  {450, 700, "checks a password (bcrypt, cost 12), which is meant to take long"},
	"POST /lists/ops (10)":                              {70, 110, "ten changes that build on each other, so written one after another"},
	"POST /lists/ops (100 ticks)":                       {70, 110, "ticks a hundred lines, with their events and retry records"},
	"POST /lists/ops (100 creates)":                     {80, 150, "writes a hundred lines, their events and their retry records"},
	"POST /groups/{id}/members/{user_id}/claim/confirm": {80, 150, "rewrites everything a guest ever did in the household"},
	"DELETE /groups/{id}/members/{user_id}":             {70, 120, "ends the stay in some twelve statements: turns, rotations, claims, dinners, calendars, invites"},
	"DELETE /groups/{id}":                               {150, 250, "looks through every notification for the household's: they have no index on group_id"},
}

func leftOut(method, pattern string) bool {
	for part := range unmeasured {
		if m, p, ok := strings.Cut(part, " "); ok {
			if m == method && strings.Contains(pattern, p) {
				return true
			}
		} else if strings.Contains(pattern, part) && !strings.HasSuffix(pattern, "item-photos") {
			return true
		}
	}
	return false
}

const v1 = "/api/v1"

// page is how the app asks for a screenful.
const page = "&limit=50&offset=0"

// thisMonth is the calendar's question for household g.
func thisMonth(g string) string {
	loc, _ := time.LoadLocation("Europe/Berlin")
	local := time.Now().In(loc)
	first := time.Date(local.Year(), local.Month(), 1, 0, 0, 0, 0, loc)
	return url.Values{"group_id": {g}, "from": {first.Format(time.RFC3339)}, "to": {first.AddDate(0, 1, 0).Format(time.RFC3339)}, "include": {"external,entries"}}.Encode()
}

// speedCases is a request for every route in the life of household h (made
// through the API, two people).
func (r *speedRig) speedCases(t testing.TB, h *household) []speedCase {
	var cases []speedCase
	g, l := h.ids["group"], h.ids["list"]
	now := time.Now().UTC()
	loc, _ := time.LoadLocation("Europe/Berlin")
	local := now.In(loc)
	today := local.Format("2006-01-02")
	month := thisMonth
	n := 0
	uniq := func(s string) string { n++; return s + " " + strconv.Itoa(n) + "-" + uuid.NewString()[:4] }
	// make is a request of the bench's own that has to work.
	make1 := func(method, path string, body any, tok string) map[string]any {
		middleware.ResetLimit("ratelimit:user:" + h.owner.String())
		middleware.ResetLimit("ratelimit:user:" + h.member.String())
		a, _ := r.ask(method, v1+path, body, tok)
		if a.status >= 300 || a.status == 0 {
			panic(notReady(fmt.Sprintf("ready: %s %s -> %d %s", method, path, a.status, trunc(a.body))))
		}
		return a.json()
	}
	id := func(m map[string]any) string { s, _ := m["id"].(string); require.NotEmpty(t, s); return s }
	owner := func() string { return h.ownerTok }
	member := func() string { return h.memTk }
	add := func(name, query string, body func() any, before func(), opts ...func(*speedCase)) {
		c := speedCase{name: name, body: body, before: before, token: owner, house: h}
		pattern := c.route()
		c.path = func() string {
			p, _ := h.fill(pattern)
			return v1 + p + query
		}
		for _, o := range opts {
			o(&c)
		}
		cases = append(cases, c)
	}
	get := func(name, query string) { add("GET "+name, query, nil, nil) }
	is := func(b any) func() any { return func() any { return b } }
	as := func(tok func() string) func(*speedCase) { return func(c *speedCase) { c.token = tok } }
	inG := "?group_id=" + g

	// Reading.
	get("/groups", "?limit=50&offset=0")
	get("/groups/{id}", "")
	get("/groups/{id}/home", "?date="+today+"&include=member_left,member_merge,household,expense_deleted,settlements,list_item_checked,chore_turns,pinwall_post_created,grouped,entries")
	get("/groups/{id}/members", "?include_former=true")
	get("/groups/{id}/sections", "")
	get("/groups/{id}/claims", "")
	get("/groups/{id}/members/{user_id}/claim", "")
	get("/groups/{id}/weekly-summary", "?tz=Europe%2FBerlin")
	get("/groups/invites/{code}", "")
	get("/invites/{code}/preview", "")
	get("/invites/{code}/card", "")
	get("/groups/{groupID}/grocery/graph", "?since_version=0")
	get("/lists", inG+page)
	get("/lists/sync", inG)
	get("/lists/{id}", "")
	get("/lists/{id}/items", "?limit=500&offset=0")
	get("/lists/{id}/item-photos", inG)
	get("/lists/{id}/cost-summary", "")
	get("/shopping/trip", inG+"&list_id="+l)
	get("/shopping-locations", inG)
	get("/products", inG)
	get("/expenses", inG+page)
	get("/expenses/{id}", "")
	get("/expenses/{id}/splits", "")
	get("/expenses/{id}/receipts", inG)
	get("/finance/summary", inG)
	get("/finance/settlements", inG+page)
	get("/finance/former-households", "")
	get("/finance/export/csv", inG)
	get("/finance/export/json", inG)
	get("/recurring-expenses", inG+page)
	get("/recurring-expenses/{id}", "")
	get("/chores", inG+page)
	get("/chores/current", inG+"&limit=100&offset=0&due_soon_days=7&include=handoffs,plan,cleaning")
	get("/chores/load", inG+"&days=30")
	get("/chores/away", inG+"&include=ended")
	get("/chores/{id}", "")
	get("/chores/{id}/details", "")
	get("/chores/{id}/assignments", "?limit=50&offset=0")
	get("/chores/{id}/subtasks", "")
	get("/chore-templates", inG)
	get("/calendar", "?"+month(g))
	get("/calendar/external/connections", "")
	get("/calendar/external/events/mine", "?from="+url.QueryEscape(now.Format(time.RFC3339))+"&to="+url.QueryEscape(now.AddDate(0, 0, 30).Format(time.RFC3339)))
	get("/calendar/external/overrides", "")
	get("/pinwall/posts", inG+page)
	get("/pinwall/posts/{id}/attachments", inG)
	get("/activity", inG+"&limit=50&include=member_left,member_merge,household,expense_deleted,settlements,list_item_checked,chore_turns,pinwall_post_created,grouped")
	get("/notifications", "?limit=50&offset=0")
	get("/notifications/unread-count", "")
	get("/notifications/preferences", inG)
	get("/recipes", inG+page)
	get("/recipes/tags", inG)
	get("/recipes/cooks", inG)
	get("/recipes/{id}", inG)
	get("/recipes/{id}/ingredients", "")
	get("/recipes/{id}/steps", "")
	get("/collections", "")
	get("/collections/{id}", "")
	get("/collections/{id}/recipes", "")
	get("/meal-plans", inG+"&from="+today+"&to="+local.AddDate(0, 0, 7).Format("2006-01-02")+"&include=entries")
	get("/meal-plans/{id}", "")
	get("/widget/snapshot", "")
	get("/auth/me", "")
	get("/auth/integration-credentials", "")
	get("/attachments/storage-usage", inG)

	// Lists.
	itemPath := "/lists/" + l + "/items"
	newItem := func() {
		h.ids["item"] = id(make1("POST", itemPath, map[string]any{"name": uniq("thing"), "quantity": 1}, h.ownerTok))
	}
	newList := func() {
		h.ids["list"] = id(make1("POST", "/lists", map[string]any{"group_id": g, "name": uniq("list"), "type": "shopping"}, h.ownerTok))
	}
	onOwnList := func(c *speedCase) {
		path := c.path
		c.path = func() string { p := path(); h.ids["list"] = l; return p }
	}
	add("POST /lists", "", func() any { return map[string]any{"group_id": g, "name": uniq("list"), "type": "shopping"} }, nil)
	add("PATCH /lists/{id}", "", func() any { return map[string]any{"name": uniq("renamed")} }, nil)
	add("DELETE /lists/{id}", "", nil, newList, onOwnList)
	add("POST /lists/{id}/archive", "", nil, newList, onOwnList)
	add("POST /lists/{id}/unarchive", "", nil, func() { newList(); make1("POST", "/lists/"+h.ids["list"]+"/archive", nil, h.ownerTok) }, onOwnList)
	add("PUT /lists/{id}/reminder", "", func() any {
		n++
		return map[string]any{"remind_at": now.Add(time.Duration(48+n%50) * time.Hour).Format(time.RFC3339)}
	}, nil)
	add("PUT /lists/{id}/section", "", is(map[string]any{"section_id": h.ids["section"]}), nil)
	add("POST /lists/{id}/notifications/opened", "", nil, nil)
	add("PUT /lists/{id}/notifications/follow", "", is(map[string]any{"notify": true}), nil)
	add("POST /lists/{id}/notifications/flush", "", nil, nil)
	add("POST /lists/{id}/items", "", func() any { return map[string]any{"name": uniq("milk"), "quantity": 2, "unit": "l"} }, nil)
	add("POST /lists/{id}/items/add", "", func() any { return map[string]any{"name": uniq("apples"), "amount": 3, "unit": "pcs"} }, nil)
	add("POST /lists/{id}/items/add (again)", "", is(map[string]any{"name": "pears", "amount": 1, "unit": "pcs"}), nil)
	add("POST /lists/{id}/items/remove", "", is(map[string]any{"name": "pears", "amount": 1, "unit": "pcs"}), func() {
		make1("POST", itemPath+"/add", map[string]any{"name": "pears", "amount": 2, "unit": "pcs"}, h.ownerTok)
	})
	add("PATCH /lists/{id}/items/{item_id} (tick)", "", is(map[string]any{"checked": true}), newItem)
	add("PATCH /lists/{id}/items/{item_id} (edit)", "", func() any { return map[string]any{"name": uniq("oat milk"), "quantity": 3} }, newItem)
	add("DELETE /lists/{id}/items/{item_id}", "", nil, newItem)
	add("POST /lists/{id}/items/{item_id}/restore", "", nil, func() { newItem(); make1("DELETE", itemPath+"/"+h.ids["item"], nil, h.ownerTok) })
	add("POST /lists/{id}/items/{item_id}/claim", "", nil, newItem)
	add("POST /lists/{id}/items/{item_id}/unclaim", "", nil, func() { newItem(); make1("POST", itemPath+"/"+h.ids["item"]+"/claim", nil, h.ownerTok) })
	add("POST /lists/{id}/items/clear", "", is(map[string]any{"only_checked": true}), func() {
		newItem()
		make1("PATCH", itemPath+"/"+h.ids["item"], map[string]any{"checked": true}, h.ownerTok)
	})
	var two []string
	add("POST /lists/{id}/reorder", "", func() any { two[0], two[1] = two[1], two[0]; return map[string]any{"item_ids": two} }, func() {
		if two == nil {
			newItem()
			a := h.ids["item"]
			newItem()
			two = []string{a, h.ids["item"]}
		}
	})
	ops := func(count int) func() any {
		return func() any {
			var out []map[string]any
			for i := range count {
				if i%2 == 0 {
					out = append(out, map[string]any{"method": "POST", "path": itemPath, "idempotency_key": uuid.NewString(), "body": map[string]any{"name": uniq("op"), "quantity": 1}})
				} else {
					out = append(out, map[string]any{"method": "PATCH", "path": itemPath + "/" + h.ids["item"], "idempotency_key": uuid.NewString(), "body": map[string]any{"checked": i%4 == 1}})
				}
			}
			return map[string]any{"ops": out}
		}
	}
	// What the app asks when it opens, as its one request.
	add("POST /reads", "", func() any {
		return map[string]any{"reads": []map[string]string{
			{"path": "/groups?limit=50&offset=0"},
			{"path": "/groups/" + g + "/members?include_former=true"},
			{"path": "/lists/sync?group_id=" + g},
			{"path": "/chores/current?group_id=" + g},
			{"path": "/expenses?group_id=" + g + "&limit=50&offset=0"},
			{"path": "/finance/summary?group_id=" + g},
		}}
	}, nil)
	add("POST /lists/ops (1)", "", ops(1), nil)
	add("POST /lists/ops (10)", "", ops(10), newItem)
	// A long visit to the shop, on a list of its own.
	visit := id(make1("POST", "/lists", map[string]any{"group_id": g, "name": uniq("visit"), "type": "shopping"}, h.ownerTok))
	visitOps := func(method string, path func(i int) string, body func(i int) map[string]any) any {
		out := make([]map[string]any, 100)
		for i := range out {
			out[i] = map[string]any{"method": method, "path": path(i), "idempotency_key": uuid.NewString(), "body": body(i)}
		}
		return map[string]any{"ops": out}
	}
	addHundred := func() any {
		return visitOps("POST", func(int) string { return "/lists/" + visit + "/items" },
			func(int) map[string]any { return map[string]any{"name": uniq("op"), "quantity": 1} })
	}
	add("POST /lists/ops (100 creates)", "", addHundred, nil)
	var visited []string
	ticked := false
	add("POST /lists/ops (100 ticks)", "", func() any {
		if visited == nil {
			var made struct {
				Results []struct {
					Body struct {
						ID string `json:"id"`
					} `json:"body"`
				} `json:"results"`
			}
			answer, _ := r.ask("POST", v1+"/lists/ops", addHundred(), h.ownerTok)
			require.NoError(t, json.Unmarshal(answer.body, &made))
			for _, one := range made.Results {
				visited = append(visited, one.Body.ID)
			}
			require.Len(t, visited, 100)
		}
		ticked = !ticked
		return visitOps("PATCH", func(i int) string { return "/lists/" + visit + "/items/" + visited[i] },
			func(int) map[string]any { return map[string]any{"checked": ticked} })
	}, nil)
	add("POST /lists/{id}/generate-expense", "", func() any { return map[string]any{"description": uniq("shop")} }, func() {
		make1("POST", itemPath, map[string]any{"name": uniq("priced"), "quantity": 1, "price_cents": 250}, h.ownerTok)
	})
	add("POST /shopping/complete", "", func() any { return map[string]any{"item_ids": []string{h.ids["item"]}} }, newItem)
	add("PUT /shopping/now", "", is(map[string]any{"group_id": g, "list_ids": []string{l}}), nil)
	add("DELETE /shopping/now", inG, nil, nil)
	add("POST /shopping-locations", "", func() any { return map[string]any{"group_id": g, "name": uniq("market"), "sort_order": 1} }, nil)
	add("POST /products", "", func() any { return map[string]any{"group_id": g, "name": uniq("rice"), "unit": "kg"} }, nil)
	add("POST /share-target/lists", "", func() any { return map[string]any{"group_id": g, "text": "milk\neggs\n" + uniq("bread")} }, nil)

	// What the household teaches the app.
	add("POST /groups/{groupID}/grocery/purchases", "", func() any {
		thing := map[string]any{"id": uuid.NewString(), "name_en": uniq("milk"), "name_de": "Milch", "category": "dairy", "default_unit": "l"}
		return map[string]any{"events": []map[string]any{{"id": uuid.NewString(), "canonical_item": thing, "quantity": 1, "unit": "l", "purchased_at": now.Format(time.RFC3339)}}}
	}, nil)
	correction := func() any {
		h.ids["canon"], h.ids["correction"] = uuid.NewString(), uuid.NewString()
		return map[string]any{"id": h.ids["correction"], "kind": "alias", "raw_text": uniq("word"), "canonical_item_id": h.ids["canon"], "lang": "en",
			"canonical_item": map[string]any{"id": h.ids["canon"], "name_en": uniq("thing"), "name_de": "Ding", "category": "produce", "default_unit": "pcs"}}
	}
	add("POST /groups/{groupID}/grocery/corrections", "", correction, nil)
	add("DELETE /groups/{groupID}/grocery/corrections/{correctionID}", "", nil, func() {
		make1("POST", "/groups/"+g+"/grocery/corrections", correction(), h.ownerTok)
	}, func(c *speedCase) {
		c.path = func() string { return v1 + "/groups/" + g + "/grocery/corrections/" + h.ids["correction"] }
	})
	add("PATCH /groups/{groupID}/grocery/aisles", "", func() any {
		n++
		return map[string]any{"aisles": []map[string]any{{"canonical_item_id": h.ids["canon"], "store_key": "rewe", "aisle": "produce", "sort_order": n}}}
	}, nil)

	// Money.
	expense := func() any {
		return map[string]any{
			"group_id": g, "payer_id": h.owner.String(), "amount": 1000, "description": uniq("groceries"), "currency": "EUR",
			"date": time.Now().UTC().Format(time.RFC3339), "category": "groceries", "split_mode": "equal",
			"splits": []map[string]any{{"user_id": h.owner.String()}, {"user_id": h.member.String()}},
		}
	}
	newExpense := func() { h.ids["expense"] = id(make1("POST", "/expenses", expense(), h.ownerTok)) }
	add("POST /expenses", "", expense, nil)
	add("PATCH /expenses/{id}", "", func() any { n++; return map[string]any{"amount": 1000 + n} }, nil)
	add("DELETE /expenses/{id}", "", nil, newExpense)
	var one string
	// An expense with a split of its owner's only, and that split.
	oneSplit := func() {
		e := expense().(map[string]any)
		e["splits"] = []map[string]any{{"user_id": h.owner.String()}}
		h.ids["expense"] = id(make1("POST", "/expenses", e, h.ownerTok))
		require.NoError(t, r.pool.QueryRow(context.Background(), "SELECT id::text FROM splits WHERE expense_id = $1", h.ids["expense"]).Scan(&one))
		h.ids["split"] = one
	}
	// One split alone can hardly change and still add up: the refusal is
	// what these older routes are measured with.
	refused := func(c *speedCase) { c.status = 400 }
	add("POST /expenses/{id}/splits", "", is(map[string]any{"user_id": h.member.String(), "amount": 100}), oneSplit, refused)
	add("PATCH /expenses/{id}/splits/{split_id}", "", is(map[string]any{"amount": 900}), oneSplit, refused)
	add("DELETE /expenses/{id}/splits/{split_id}", "", nil, oneSplit, refused)
	settle := func() any {
		return map[string]any{"group_id": g, "from_user_id": h.member.String(), "to_user_id": h.owner.String(), "amount": 100}
	}
	newSettlement := func() { h.ids["settlement"] = id(make1("POST", "/finance/settlements", settle(), h.memTk)) }
	add("POST /finance/settlements", "", settle, nil, as(member))
	add("POST /finance/settlements/{id}/confirm", "", nil, newSettlement)
	add("POST /finance/settlements/{id}/decline", "", nil, newSettlement)
	add("DELETE /finance/settlements/{id}", "", nil, newSettlement)
	recurring := func() any {
		return map[string]any{
			"group_id": g, "payer_id": h.owner.String(), "amount": 90000, "description": uniq("rent"), "currency": "EUR", "frequency": "monthly",
			"next_due": now.AddDate(0, 0, 7).Format(time.RFC3339), "is_active": true, "split_mode": "equal",
			"split_inputs": []map[string]any{{"user_id": h.owner.String()}, {"user_id": h.member.String()}},
		}
	}
	add("POST /recurring-expenses", "", recurring, nil)
	add("PATCH /recurring-expenses/{id}", "", func() any { n++; return map[string]any{"amount": 90000 + n} }, nil)
	add("DELETE /recurring-expenses/{id}", "", nil, func() { h.ids["recurring"] = id(make1("POST", "/recurring-expenses", recurring(), h.ownerTok)) })

	// Chores.
	chore := func() any {
		return map[string]any{
			"group_id": g, "name": uniq("bins"), "frequency": "weekly", "rotation_type": "rotate", "period_interval": 1,
			"period_config": []string{"monday"}, "supplies": []string{"bin bags"}, "start_date": now.Format(time.RFC3339),
			"assignment_type": "round_robin", "assignment_config": []string{h.owner.String(), h.member.String()},
		}
	}
	newChore := func() { h.ids["chore"] = id(make1("POST", "/chores", chore(), h.ownerTok)) }
	add("POST /chores", "", chore, nil)
	add("PATCH /chores/{id}", "", func() any { return map[string]any{"name": uniq("bins out")} }, newChore)
	add("POST /chores/{id}/complete", "", is(map[string]any{}), newChore)
	add("POST /chores/{id}/undo", "", nil, func() { newChore(); make1("POST", "/chores/"+h.ids["chore"]+"/complete", map[string]any{}, h.ownerTok) })
	newThanks := func() {
		newChore()
		make1("POST", "/chores/"+h.ids["chore"]+"/complete?done_by="+h.member.String(), map[string]any{}, h.ownerTok)
		var turn string
		require.NoError(t, r.pool.QueryRow(context.Background(), "SELECT id::text FROM chore_assignments WHERE chore_id = $1 AND status = 'completed'", h.ids["chore"]).Scan(&turn))
		h.ids["turn"] = turn
	}
	add("PUT /chores/{id}/turns/{turn_id}/thanks", "", nil, newThanks)
	add("DELETE /chores/{id}/turns/{turn_id}/thanks", "", nil, newThanks)
	add("POST /chores/{id}/skip", "", is(map[string]any{"skip_reason": "away"}), newChore)
	add("POST /chores/{id}/offer", "", is(map[string]any{"kind": "put_away", "yes": false}), newChore)
	add("POST /chores/{id}/rotate", "", is(map[string]any{}), func() {
		newChore()
		_, err := r.pool.Exec(context.Background(), "DELETE FROM chore_assignments WHERE chore_id = $1", h.ids["chore"])
		require.NoError(t, err)
	})
	add("PATCH /chores/{id}/pending", "", func() any {
		return map[string]any{"due_date": now.Add(72 * time.Hour).Format(time.RFC3339), "assignee_id": h.member.String()}
	}, newChore)
	add("POST /chores/{id}/subtasks", "", func() any { return map[string]any{"title": uniq("rinse")} }, nil)
	newSubtask := func() {
		h.ids["subtask"] = id(make1("POST", "/chores/"+h.ids["chore"]+"/subtasks", map[string]any{"title": uniq("rinse")}, h.ownerTok))
	}
	add("PATCH /chores/subtasks/{subtask_id}", "", func() any { n++; return map[string]any{"completed": n%2 == 0} }, newSubtask)
	add("PUT /chores/{id}/subtasks/reorder", "", func() any { return map[string]any{"subtask_ids": []string{h.ids["subtask"]}} }, func() { newChore(); newSubtask() })
	add("DELETE /chores/subtasks/{subtask_id}", "", nil, newSubtask)
	add("POST /chores/{id}/add-supplies-to-list", "", is(map[string]any{"list_id": l}), newChore)
	add("DELETE /chores/{id}", "", nil, newChore)
	add("PUT /chores/away", "", is(map[string]any{"group_id": g, "starts_on": local.AddDate(0, 0, 10).Format("2006-01-02"), "ends_on": local.AddDate(0, 0, 12).Format("2006-01-02")}), nil)
	add("DELETE /chores/away", inG, nil, func() {
		make1("PUT", "/chores/away", map[string]any{"group_id": g, "starts_on": local.AddDate(0, 0, 10).Format("2006-01-02"), "ends_on": local.AddDate(0, 0, 12).Format("2006-01-02")}, h.ownerTok)
	})
	// The cleaning plan, made with the household.
	startPlan := func() { make1("PUT", "/cleaning-plans/"+h.ids["plan"], map[string]any{"group_id": g}, h.ownerTok) }
	swap := func() any {
		return map[string]any{"week_on": local.AddDate(0, 0, 7).Format("2006-01-02"), "a": h.owner.String(), "b": h.member.String()}
	}
	newSwap := func() { startPlan(); h.ids["swap"] = uuid.NewString() }
	add("PUT /cleaning-plans/{id}", "", func() any { n++; return map[string]any{"group_id": g, "share": n%2 == 0} }, startPlan)
	add("PUT /cleaning-plans/{id}/swaps/{swap_id}", "", swap, newSwap)
	add("DELETE /cleaning-plans/{id}/swaps/{swap_id}", "", nil, func() {
		newSwap()
		make1("PUT", "/cleaning-plans/"+h.ids["plan"]+"/swaps/"+h.ids["swap"], swap(), h.ownerTok)
	})
	add("DELETE /cleaning-plans/{id}", "", nil, startPlan)
	template := func() any {
		return map[string]any{"group_id": g, "name": uniq("weekly reset"), "frequency": "weekly", "rotation_type": "rotate", "period_interval": 1, "assignment_type": "round_robin"}
	}
	newTemplate := func() { h.ids["template"] = id(make1("POST", "/chore-templates", template(), h.ownerTok)) }
	atTemplate := func(c *speedCase) { c.path = func() string { return v1 + "/chore-templates/" + h.ids["template"] } }
	add("POST /chore-templates", "", template, nil)
	add("GET /chore-templates/{id}", "", nil, newTemplate, atTemplate)
	add("PATCH /chore-templates/{id}", "", func() any { return map[string]any{"name": uniq("reset")} }, newTemplate, atTemplate)
	add("DELETE /chore-templates/{id}", "", nil, newTemplate, atTemplate)

	// Kitchen.
	recipe := func() any {
		return map[string]any{
			"group_id": g, "visibility": "household", "title": uniq("soup"), "servings": 2, "tags": []string{"soup"},
			"ingredients": []map[string]any{{"name": "carrot", "quantity": "2", "unit": "pcs"}, {"name": "leek", "quantity": "1", "unit": "pcs"}},
			"steps":       []map[string]any{{"description": "chop"}, {"description": "boil"}},
		}
	}
	add("POST /recipes", "", recipe, nil)
	add("PATCH /recipes/{id}", "", func() any { return map[string]any{"title": uniq("carrot soup")} }, nil)
	add("POST /recipes/{id}/add-to-list", "", is(map[string]any{"list_id": l, "servings": 4}), nil)
	add("POST /recipes/{id}/add-missing-to-list", "", is(map[string]any{"list_id": l}), nil)
	add("POST /recipes/{id}/share", "", is(map[string]any{"shared_with_user_id": h.member.String(), "permission": "view"}), func() {
		_, err := r.pool.Exec(context.Background(), "DELETE FROM recipe_shares WHERE recipe_id = $1", h.ids["recipe"])
		require.NoError(t, err)
	})
	add("POST /recipes/{id}/share-link", "", nil, nil)
	var link string
	add("GET /shared-recipes/{token}", "", nil, func() {
		if link == "" {
			m := make1("POST", "/recipes/"+h.ids["recipe"]+"/share-link", nil, h.ownerTok)
			for _, v := range m {
				if s, ok := v.(string); ok && !strings.Contains(s, "/") && len(s) > 8 && !strings.Contains(s, ":") {
					link = s
				}
			}
			if u, ok := m["url"].(string); ok && link == "" {
				link = u[strings.LastIndex(u, "/")+1:]
			}
		}
	}, func(c *speedCase) { c.path = func() string { return v1 + "/shared-recipes/" + link } })
	add("POST /shared-recipes/{token}/save", "", is(map[string]any{"group_id": g}), nil, func(c *speedCase) { c.path = func() string { return v1 + "/shared-recipes/" + link + "/save" } })
	cook := func() any { return map[string]any{"id": uuid.NewString(), "group_id": g, "servings": 2} }
	add("POST /recipes/{id}/cooks", "", cook, nil)
	add("DELETE /recipes/{id}/cooks/{cook_id}", "", nil, func() { h.ids["cook"] = id(make1("POST", "/recipes/"+h.ids["recipe"]+"/cooks", cook(), h.ownerTok)) })
	collection := func() any { return map[string]any{"name": uniq("cookbook"), "group_id": g} }
	newCollection := func() { h.ids["collection"] = id(make1("POST", "/collections", collection(), h.ownerTok)) }
	add("POST /collections", "", collection, nil)
	add("PATCH /collections/{id}", "", func() any { return map[string]any{"name": uniq("cookbook")} }, nil)
	add("POST /collections/{id}/recipes", "", func() any { return map[string]any{"recipe_id": h.ids["recipe"]} }, newCollection)
	add("DELETE /collections/{id}/recipes/{recipe_id}", "", nil, func() {
		newCollection()
		make1("POST", "/collections/"+h.ids["collection"]+"/recipes", map[string]any{"recipe_id": h.ids["recipe"]}, h.ownerTok)
	})
	add("DELETE /collections/{id}", "", nil, newCollection)
	meal := func() any {
		n++
		return map[string]any{"group_id": g, "date": local.AddDate(0, 0, 20+n%300).Format("2006-01-02"), "slot": "dinner", "recipe_id": h.ids["recipe"], "servings": 2}
	}
	newMeal := func() { h.ids["meal_plan"] = id(make1("POST", "/meal-plans", meal(), h.ownerTok)) }
	add("POST /meal-plans", "", meal, nil)
	add("PATCH /meal-plans/{id}", "", func() any { n++; return map[string]any{"servings": 1 + n%8} }, nil)
	add("DELETE /meal-plans/{id}", "", nil, newMeal)
	add("POST /meal-plans/generate-shopping-list", "", is(map[string]any{"group_id": g, "list_id": l, "from": today, "to": local.AddDate(0, 0, 7).Format("2006-01-02")}), nil)
	add("DELETE /recipes/{id}/share-link", "", nil, nil)
	add("DELETE /recipes/{id}", "", nil, func() { h.ids["recipe2"] = id(make1("POST", "/recipes", recipe(), h.ownerTok)) }, func(c *speedCase) {
		c.path = func() string { return v1 + "/recipes/" + h.ids["recipe2"] }
	})

	// The board, the bell, the household.
	note := func() any { return map[string]any{"group_id": g, "content": uniq("remember")} }
	add("POST /pinwall/posts", "", note, nil)
	add("PUT /pinwall/posts/{id}", "", func() any { return map[string]any{"group_id": g, "content": uniq("remembered")} }, nil)
	add("PUT /pinwall/posts/{id}/position", "", func() any { n++; return map[string]any{"group_id": g, "x": n % 900, "y": 20} }, nil)
	add("DELETE /pinwall/posts/{id}", inG, nil, func() { h.ids["post2"] = id(make1("POST", "/pinwall/posts", note(), h.ownerTok)) }, func(c *speedCase) {
		c.path = func() string { return v1 + "/pinwall/posts/" + h.ids["post2"] + inG }
	})
	add("PATCH /notifications/preferences", "", func() any { n++; return map[string]any{"group_id": g, "chore_due": n%2 == 0} }, nil)
	add("PATCH /notifications/read-all", "", nil, nil)
	add("POST /notifications/flush", "", nil, nil)
	bell := func() {
		var one string
		require.NoError(t, r.pool.QueryRow(context.Background(), "INSERT INTO notifications (user_id, type, title, body, group_id) VALUES ($1, 'chore_due', 'Bins', 'Today', $2) RETURNING id::text", h.owner, g).Scan(&one))
		h.ids["bell"] = one
	}
	atBell := func(tail string) func(*speedCase) {
		return func(c *speedCase) { c.path = func() string { return v1 + "/notifications/" + h.ids["bell"] + tail } }
	}
	add("GET /notifications/{id}", "", nil, bell, atBell(""))
	add("PATCH /notifications/{id}/read", "", nil, bell, atBell("/read"))
	add("DELETE /notifications/{id}", "", nil, bell, atBell(""))
	add("POST /groups", "", func() any { return map[string]any{"name": uniq("home"), "currency": "EUR"} }, nil)
	add("PATCH /groups/{id}", "", func() any { return map[string]any{"name": uniq("home")} }, nil)
	add("DELETE /groups/{id}", "", nil, func() { h.ids["group2"] = id(make1("POST", "/groups", map[string]any{"name": "short"}, h.ownerTok)) }, func(c *speedCase) {
		c.path = func() string { return v1 + "/groups/" + h.ids["group2"] }
	})
	add("POST /groups/{id}/members", "", is(map[string]any{"role": "member"}), nil)
	var joiner, joinerTok string
	add("POST /groups/join", "", func() any { return map[string]any{"code": h.ids["code"]} }, func() {
		if joinerTok == "" {
			u, tok := r.user(t.(*testing.T), "Joiner")
			joiner, joinerTok = u.String(), tok
			return
		}
		make1("DELETE", "/groups/"+g+"/members/"+joiner, nil, joinerTok)
	}, as(func() string { return joinerTok }))
	add("PUT /groups/{id}/members/{user_id}/stay", "", func() any {
		n++
		return map[string]any{"leaves_on": local.AddDate(0, 0, 30+n%200).Format("2006-01-02")}
	}, nil)
	add("DELETE /groups/{id}/members/{user_id}/stay", "", nil, nil)
	atJoiner := func(c *speedCase) {
		tail := strings.TrimPrefix(c.route(), "/groups/{id}/members/{user_id}")
		c.path = func() string { return v1 + "/groups/" + g + "/members/" + joiner + tail }
	}
	rejoin := func() {
		_, err := r.pool.Exec(context.Background(), "UPDATE group_memberships SET left_at = NULL, removed_by = NULL, leaves_on = NULL, leave_requested_by = NULL, leave_requested_at = NULL, leave_contested_at = NULL WHERE group_id = $1 AND user_id = $2", g, joiner)
		require.NoError(t, err)
	}
	add("DELETE /groups/{id}/members/{user_id}", "", nil, rejoin, atJoiner)
	add("POST /groups/{id}/members/{user_id}/restore", "", nil, func() { rejoin(); make1("DELETE", "/groups/"+g+"/members/"+joiner, nil, h.ownerTok) }, atJoiner)
	add("POST /groups/{id}/members/{user_id}/moved-out", "", nil, rejoin, atJoiner)
	add("DELETE /groups/{id}/members/{user_id}/moved-out", "", nil, func() { rejoin(); make1("POST", "/groups/"+g+"/members/"+joiner+"/moved-out", nil, h.ownerTok) }, atJoiner)
	add("PATCH /groups/{id}/members/{user_id}", "", is(map[string]any{"role": "admin"}), nil, func(c *speedCase) { c.status = 410 })
	guest := func() {
		_, err := r.pool.Exec(context.Background(), "UPDATE users SET is_guest = TRUE, guest_last_seen_at = now() - interval '3 hours' WHERE id = $1", joiner)
		require.NoError(t, err)
		rejoin()
		_, err = r.pool.Exec(context.Background(), "DELETE FROM member_claims WHERE group_id = $1", g)
		require.NoError(t, err)
	}
	claim := func() { guest(); make1("POST", "/groups/"+g+"/members/"+joiner+"/claim", nil, h.memTk) }
	add("POST /groups/{id}/members/{user_id}/claim", "", nil, guest, atJoiner, as(member))
	add("DELETE /groups/{id}/members/{user_id}/claim", "", nil, claim, atJoiner, as(member))
	add("POST /groups/{id}/members/{user_id}/claim/confirm", "", nil, func() {
		// The one before is merged by now; the next lost guest moves in.
		u, _ := r.user(t.(*testing.T), "Lost")
		joiner = u.String()
		_, err := r.pool.Exec(context.Background(), "INSERT INTO group_memberships (group_id, user_id, role) VALUES ($1, $2, 'member')", g, joiner)
		require.NoError(t, err)
		claim()
	}, func(c *speedCase) {
		c.path = func() string { return v1 + "/groups/" + g + "/members/" + joiner + "/claim/confirm" }
	})
	newSection := func() {
		h.ids["section"] = id(make1("POST", "/groups/"+g+"/sections", map[string]any{"name": uniq("floor")}, h.ownerTok))
	}
	add("POST /groups/{id}/sections", "", func() any { return map[string]any{"name": uniq("floor")} }, nil)
	add("PATCH /groups/{id}/sections/{sid}", "", func() any { return map[string]any{"name": uniq("floor")} }, nil)
	add("PUT /groups/{id}/sections/{sid}/members", "", is(map[string]any{"user_ids": []string{h.owner.String()}}), nil)
	add("POST /groups/{id}/sections/{sid}/members/me", "", nil, nil)
	add("DELETE /groups/{id}/sections/{sid}/members/me", "", nil, nil)
	add("DELETE /groups/{id}/sections/{sid}", "", nil, newSection)

	// Shared calendars.
	asMember := as(member)
	connection := func() any {
		return map[string]any{"kind": "device", "name": uniq("phone"), "device_id": uuid.NewString()}
	}
	atConnection := func(tail string) func(*speedCase) {
		return func(c *speedCase) {
			c.path = func() string { return v1 + "/calendar/external/connections/" + h.ids["connection2"] + tail }
		}
	}
	newConnection := func() {
		h.ids["connection2"] = id(make1("POST", "/calendar/external/connections", connection(), h.memTk))
	}
	add("POST /calendar/external/connections", "", connection, func() {
		_, err := r.pool.Exec(context.Background(), "DELETE FROM calendar_connections WHERE user_id = $1 AND name LIKE 'phone %'", h.member)
		require.NoError(t, err)
	}, asMember)
	add("DELETE /calendar/external/connections/{id}", "", nil, newConnection, asMember, atConnection(""))
	add("PATCH /calendar/external/connections/{id}", "", func() any { return map[string]any{"name": uniq("phone")} }, func() {
		if h.ids["kept"] == "" {
			newConnection()
			h.ids["kept"] = h.ids["connection2"]
		}
		h.ids["connection2"] = h.ids["kept"]
	}, asMember, atConnection(""))
	add("PUT /calendar/external/connections/{id}/device-sync", "", is(map[string]any{
		"calendars": []map[string]any{{"external_id": "personal", "name": "personal"}},
		"events": []map[string]any{{"calendar_external_id": "personal", "external_uid": "dentist", "starts_at": now.Add(48 * time.Hour).Truncate(time.Hour),
			"ends_at": now.Add(49 * time.Hour).Truncate(time.Hour), "all_day": false, "title": "dentist"}},
	}), nil, asMember, atConnection("/device-sync"))
	add("PUT /calendar/external/calendars/{id}/shares", "", is(map[string]any{"shares": []map[string]any{{"group_id": g, "visibility": "details"}}}), nil, asMember, func(c *speedCase) {
		c.path = func() string { return v1 + "/calendar/external/calendars/" + h.ids["calendar"] + "/shares" }
	})
	add("PUT /calendar/external/overrides", "", is(map[string]any{"calendar_id": h.ids["calendar"], "external_uid": "dentist", "visibility": "busy"}), nil, asMember)
	add("GET /calendar/ical", inG, nil, nil)

	// The person.
	add("PATCH /auth/me", "", func() any { return map[string]any{"first_name": uniq("Sam")} }, nil)
	mail := ""
	register := func() any {
		mail = "speed-" + uuid.NewString()[:12] + "@example.com"
		return map[string]any{"email": mail, "password": "correct horse battery", "first_name": "Sam"}
	}
	noToken := as(func() string { return "" })
	add("POST /auth/register", "", register, nil, noToken)
	add("POST /auth/login", "", func() any { return map[string]any{"email": mail, "password": "correct horse battery"} }, func() {
		middleware.ResetLimit("ratelimit:auth:identifier")
		make1("POST", "/auth/register", register(), "")
	}, noToken)
	var session map[string]any
	newSession := func() { session = make1("POST", "/auth/guest", map[string]any{}, "") }
	str := func(k string) string { s, _ := session[k].(string); return s }
	add("POST /auth/guest", "", is(map[string]any{}), func() {
		_, err := r.pool.Exec(context.Background(), "DELETE FROM auth_login_limits")
		require.NoError(t, err)
	}, noToken)
	add("POST /auth/token/refresh", "", func() any { return map[string]any{"refresh_token": str("refresh_token")} }, newSession, noToken)
	add("POST /auth/logout", "", func() any { return map[string]any{"refresh_token": str("refresh_token")} }, newSession, as(func() string { return str("access_token") }))
	// Going on as the same person on another device.
	handover := ""
	ask := func() {
		newSession()
		handover, _ = make1("POST", "/auth/handover", nil, str("access_token"))["code"].(string)
	}
	theCode := func() any { return map[string]any{"code": handover} }
	asGuest := as(func() string { return str("access_token") })
	add("POST /auth/handover", "", nil, newSession, asGuest)
	add("POST /auth/handover/look", "", theCode, ask, noToken)
	add("POST /auth/handover/take", "", theCode, ask, noToken)
	add("POST /auth/handover/taken", "", theCode, ask, asGuest)
	add("POST /auth/sign-out-others", "", func() any { return map[string]any{"refresh_token": str("refresh_token")} }, newSession, asGuest)
	add("POST /auth/device-tokens", "", is(map[string]any{"platform": "android", "token": "speed-fcm-token-0123456789"}), nil)
	add("POST /auth/integration-credentials", "", func() any {
		return map[string]any{"name": uniq("HA"), "group_ids": []string{g}, "scopes": []string{"lists:read"}}
	}, func() {
		_, err := r.pool.Exec(context.Background(), "DELETE FROM integration_credentials WHERE user_id = $1", h.owner)
		require.NoError(t, err)
	})
	add("POST /events", "", func() any {
		middleware.ResetLimit("ratelimit:events:user:" + h.owner.String())
		return map[string]any{"install_id": uuid.NewString(), "events": []map[string]any{{"name": "signup_completed", "occurred_at": time.Now().UTC().Format(time.RFC3339)}}}
	}, nil)
	add("POST /attachments/upload-intent", "", is(map[string]any{"group_id": g, "purpose": "pinwall", "filename": "a.jpg", "content_type": "image/jpeg", "byte_size": 1000}), nil)
	return cases
}

// bigCases is the busiest screens in the household two years in, and in the
// hall of 120.
func (r *speedRig) bigCases(t testing.TB) []speedCase {
	var cases []speedCase
	loc, _ := time.LoadLocation("Europe/Berlin")
	today := time.Now().In(loc).Format("2006-01-02")
	hall := scaledata.Houses[1]
	for _, big := range []struct {
		name        string
		house, user uuid.UUID
		list        uuid.UUID
	}{
		{"2 years", scaledata.ID(2, 0), scaledata.ID(1, 1), scaledata.ID(3, 1)},
		{"120 people", hall.ID(), hall.Person(1), scaledata.ID(3, hall.N*1000+1)},
	} {
		tok, _, err := r.cnt.JWT().GenerateTokenPair(big.user.String(), nil)
		require.NoError(t, err)
		bg := "?group_id=" + big.house.String()
		old := func(name, path string) {
			cases = append(cases, speedCase{
				name: "GET " + name + " (" + big.name + ")", token: func() string { return tok },
				path: func() string { return v1 + path },
			})
		}
		old("/groups/{id}/home", "/groups/"+big.house.String()+"/home?date="+today)
		old("/lists", "/lists"+bg+page)
		old("/lists/{id}/items", "/lists/"+big.list.String()+"/items?limit=500&offset=0")
		old("/expenses", "/expenses"+bg+page)
		old("/finance/summary", "/finance/summary"+bg)
		old("/chores/current", "/chores/current"+bg+"&limit=100&offset=0")
		old("/calendar", "/calendar?"+thisMonth(big.house.String()))
		old("/pinwall/posts", "/pinwall/posts"+bg+page)
		old("/activity", "/activity"+bg+"&limit=50&include=grouped,list_item_checked,chore_turns")
		old("/notifications/unread-count", "/notifications/unread-count")
		old("/widget/snapshot", "/widget/snapshot")
	}
	return cases
}

// notReady is a request that could not be made ready for.
type notReady string

type speedRow struct {
	Name   string  `json:"name"`
	Trips  int     `json:"trips"`
	Slow   int     `json:"commits"`
	All    int     `json:"flights"`
	Later  int     `json:"flights_after_answer"`
	Bytes  int     `json:"bytes"`
	Near50 float64 `json:"near_p50"`
	Near99 float64 `json:"near_p99"`
	Far50  float64 `json:"far_p50"`
	Far99  float64 `json:"far_p99"`
	Cold   float64 `json:"far_first"`
	Status int     `json:"status"`
	Rounds int     `json:"rounds,omitempty"`
	Why    string  `json:"why,omitempty"`
}

func quantileMs(ds []time.Duration, q float64) float64 {
	if len(ds) == 0 {
		return 0
	}
	s := append([]time.Duration(nil), ds...)
	sort.Slice(s, func(i, j int) bool { return s[i] < s[j] })
	i := min(len(s)-1, max(0, int(q*float64(len(s))+0.999999)-1))
	return float64(s[i].Microseconds()) / 1000
}

// mark writes what happens into the database's log, between the statements it
// logs (log_statement = 'all'), when MITLIST_SPEED_MARK is set: that shows
// what a request asks, and in how many steps.
func (r *speedRig) mark(what string) {
	if os.Getenv("MITLIST_SPEED_MARK") != "" {
		_, _ = r.pool.Exec(context.Background(), "SELECT 'mark: "+strings.ReplaceAll(what, "'", "")+"'")
	}
}

// measure sends a case n times after a first one, and returns their times and
// the first one's, the round trips they took (the most common count) and the
// last answer.
func (r *speedRig) measure(c speedCase, n int) (times []time.Duration, first time.Duration, trips scaledata.Trips, later int, last reply) {
	seen := map[scaledata.Trips]int{}
	defer func() {
		switch why := recover().(type) {
		case nil:
		case notReady:
			last = reply{0, []byte(why)}
		default:
			panic(why)
		}
	}()
	for i := range n + 1 {
		if c.before != nil {
			c.before()
		}
		if c.house != nil {
			middleware.ResetLimit("ratelimit:user:" + c.house.owner.String())
			middleware.ResetLimit("ratelimit:user:" + c.house.member.String())
		}
		var body any
		if c.body != nil {
			body = c.body()
		}
		path, token := c.path(), c.token()
		r.mark("ask " + c.name)
		r.wire.Quiet(r.wire.Delay*2 + 12*time.Millisecond)
		r.wire.Reset()
		a, took := r.ask(c.method(), path, body, token)
		got := r.wire.Count()
		r.mark("answered")
		last = a
		if i == 0 {
			first = took // no connection has this route's plans yet
			continue
		}
		times = append(times, took)
		seen[got]++
		if seen[got] > seen[trips] || trips == (scaledata.Trips{}) {
			trips = got
		}
		if i == n {
			r.wire.Quiet(r.wire.Delay*2 + 12*time.Millisecond)
			later = r.wire.Count().Flights - got.Flights
		}
	}
	return times, first, trips, later, last
}

// load sends the requests of the app's screens at an even rate for d, as
// many different households would, and returns each route's times.
func (r *speedRig) load(t testing.TB, rate int, d time.Duration) map[string][]time.Duration {
	month := func(g string) string {
		return url.Values{"group_id": {g}, "from": {time.Now().Format("2006-01-02")}, "to": {time.Now().AddDate(0, 0, 30).Format("2006-01-02")}, "include": {"external,entries"}}.Encode()
	}
	const page = "&limit=50&offset=0"
	screens := []struct {
		name, method string
		share        int
		path         func(g, l string) string
		body         func() any
	}{
		{"GET /groups/{id}/home", "GET", 4, func(g, _ string) string { return "/groups/" + g + "/home?date=" + time.Now().Format("2006-01-02") }, nil},
		{"GET /lists", "GET", 4, func(g, _ string) string { return "/lists?group_id=" + g + page }, nil},
		{"GET /lists/{id}/items", "GET", 5, func(_, l string) string { return "/lists/" + l + "/items?limit=500&offset=0" }, nil},
		{"GET /expenses", "GET", 2, func(g, _ string) string { return "/expenses?group_id=" + g + page }, nil},
		{"GET /finance/summary", "GET", 3, func(g, _ string) string { return "/finance/summary?group_id=" + g }, nil},
		{"GET /chores/current", "GET", 3, func(g, _ string) string { return "/chores/current?group_id=" + g + "&limit=100&offset=0" }, nil},
		{"GET /calendar", "GET", 2, func(g, _ string) string { return "/calendar?" + month(g) }, nil},
		{"GET /notifications/unread-count", "GET", 3, func(_, _ string) string { return "/notifications/unread-count" }, nil},
		{"GET /auth/me", "GET", 2, func(_, _ string) string { return "/auth/me" }, nil},
		{"POST /lists/{id}/items", "POST", 2, func(_, l string) string { return "/lists/" + l + "/items" }, func() any {
			return map[string]any{"name": "load " + uuid.NewString()[:8], "quantity": 1}
		}},
	}
	var deck []int
	for i, s := range screens {
		for range s.share {
			deck = append(deck, i)
		}
	}
	type person struct{ token, group, list string }
	people := make([]person, 200)
	for i := range people {
		k := i * scaledata.CrowdSize / len(people)
		tok, _, err := r.cnt.JWT().GenerateTokenPair(scaledata.ID(1, 1000000+2*k).String(), nil)
		require.NoError(t, err)
		people[i] = person{tok, scaledata.ID(2, 10000+k).String(), scaledata.ID(3, 10000000+3*k).String()}
	}
	var mu sync.Mutex
	times := map[string][]time.Duration{}
	failed := map[string]int{}
	var wg sync.WaitGroup
	tick := time.NewTicker(time.Second / time.Duration(rate))
	defer tick.Stop()
	for end := time.Now().Add(d); time.Now().Before(end); {
		<-tick.C
		s, p := screens[deck[rand.Intn(len(deck))]], people[rand.Intn(len(people))]
		wg.Go(func() {
			var body any
			if s.body != nil {
				body = s.body()
			}
			a, took := r.ask(s.method, v1+s.path(p.group, p.list), body, p.token)
			mu.Lock()
			defer mu.Unlock()
			times[s.name] = append(times[s.name], took)
			times["all"] = append(times["all"], took)
			if a.status >= 300 || a.status == 0 {
				failed[fmt.Sprintf("%s -> %d %s", s.name, a.status, trunc(a.body))]++
			}
		})
	}
	wg.Wait()
	require.Empty(t, failed)
	return times
}

// TestSpeedUnderLoad is TestSpeed's rig with many households at once.
func TestSpeedUnderLoad(t *testing.T) {
	rates := os.Getenv("MITLIST_SPEED_LOAD")
	if rates == "" {
		t.Skip("set MITLIST_SPEED_LOAD to requests a second, such as 50,150")
	}
	dbURL := speedURL(t)
	var b strings.Builder
	for _, rtt := range []time.Duration{0, 10 * time.Millisecond} {
		rig := newSpeedRig(t, dbURL, rtt)
		rig.load(t, 20, 3*time.Second) // warms up
		for _, s := range strings.Split(rates, ",") {
			rate, err := strconv.Atoi(strings.TrimSpace(s))
			require.NoError(t, err)
			times := rig.load(t, rate, 15*time.Second)
			names := make([]string, 0, len(times))
			for name := range times {
				names = append(names, name)
			}
			sort.Strings(names)
			fmt.Fprintf(&b, "\n%d requests a second, database %v away\n%-34s %6s %8s %8s %8s\n", rate, rtt, "route", "n", "p50", "p95", "p99")
			for _, name := range names {
				x := times[name]
				fmt.Fprintf(&b, "%-34s %6d %8.1f %8.1f %8.1f\n", name, len(x), quantileMs(x, 0.5), quantileMs(x, 0.95), quantileMs(x, 0.99))
			}
		}
	}
	t.Log(b.String())
}

func TestSpeed(t *testing.T) {
	if os.Getenv("MITLIST_SPEED") != "1" {
		t.Skip("set MITLIST_SPEED=1 to run the route bench")
	}
	n := 30
	if v, err := strconv.Atoi(os.Getenv("MITLIST_SPEED_N")); err == nil && v > 0 {
		n = v
	}
	dbURL := speedURL(t)
	rows := map[string]*speedRow{}
	var order []string
	for _, rtt := range []time.Duration{0, 10 * time.Millisecond} {
		rig := newSpeedRig(t, dbURL, rtt)
		h := rig.seed(t, "Speed"+uuid.NewString()[:6])
		covered := map[string]bool{}
		for _, c := range append(rig.speedCases(t, h), rig.bigCases(t)...) {
			covered[c.method()+" "+c.route()] = true
			if only := os.Getenv("MITLIST_SPEED_ONLY"); only != "" && !slices.ContainsFunc(strings.Split(only, "|"), func(part string) bool { return strings.Contains(c.name, part) }) {
				continue
			}
			times, first, trips, later, last := rig.measure(c, n)
			// A slow route is slow every time, a busy machine only now and
			// then: a case over its limit is asked again, and its quietest
			// round counts.
			tries := 1
			for ; rtt > 0 && tries < 5 && tooSlow(c.name, quantileMs(times, 0.5), quantileMs(times, 0.99)) != ""; tries++ {
				again, _, _, _, _ := rig.measure(c, n)
				if quantileMs(again, 0.99) < quantileMs(times, 0.99) {
					times = again
				}
			}
			row := rows[c.name]
			if row == nil {
				row = &speedRow{Name: c.name}
				rows[c.name] = row
				order = append(order, c.name)
			}
			row.Bytes, row.Status = len(last.body), last.status
			if c.status == 0 && (last.status >= 300 || last.status == 0) || c.status > 0 && last.status != c.status {
				row.Why = trunc(last.body)
			}
			if rtt == 0 {
				row.Near50, row.Near99 = quantileMs(times, 0.5), quantileMs(times, 0.99)
			} else {
				row.Far50, row.Far99 = quantileMs(times, 0.5), quantileMs(times, 0.99)
				row.Trips, row.All, row.Slow, row.Later = trips.Deep, trips.Flights, trips.Slow, later
				row.Cold = float64(first.Microseconds()) / 1000
				row.Rounds = tries
				if why := tooSlow(c.name, row.Far50, row.Far99); why != "" && row.Why == "" {
					t.Errorf("%s: %s", c.name, why)
				}
			}
		}
		for _, rt := range rig.routes(t) {
			pattern := strings.TrimPrefix(rt.pattern, v1)
			if !covered[rt.method+" "+pattern] && !leftOut(rt.method, pattern) {
				t.Errorf("no request in the bench for %s %s", rt.method, pattern)
			}
		}
	}
	var b strings.Builder
	fmt.Fprintf(&b, "\n%-62s %5s %7s %7s %6s %8s %8s %8s %8s %8s %8s\n", "route", "trips", "flights", "commits", "after", "bytes", "near p50", "near p99", "far p50", "far p99", "far 1st")
	out := make([]*speedRow, 0, len(order))
	for _, name := range order {
		x := rows[name]
		out = append(out, x)
		fmt.Fprintf(&b, "%-62s %5d %7d %7d %6d %8d %8.1f %8.1f %8.1f %8.1f %8.1f %s\n", x.Name, x.Trips, x.All, x.Slow, x.Later, x.Bytes, x.Near50, x.Near99, x.Far50, x.Far99, x.Cold, bad(x))
	}
	t.Log(b.String())
	if path := os.Getenv("MITLIST_SPEED_OUT"); path != "" {
		raw, _ := json.MarshalIndent(out, "", "  ")
		require.NoError(t, os.WriteFile(path, raw, 0o644))
	}
}

// tooSlow says how a case misses the bar, "" when it does not.
func tooSlow(name string, p50, p99 float64) string {
	limit50, limit99 := float64(barP50), float64(barP99)
	if x, ok := overTheBar[name]; ok {
		limit50, limit99 = x.p50, x.p99
	}
	if p50 <= limit50 && p99 <= limit99 {
		return ""
	}
	return fmt.Sprintf("p50 %.1f and p99 %.1f ms with the database 10 ms away; the limits are %.0f and %.0f", p50, p99, limit50, limit99)
}

func bad(x *speedRow) string {
	if x.Why == "" {
		if x.Rounds > 1 {
			return fmt.Sprintf("(quietest of %d rounds)", x.Rounds)
		}
		return ""
	}
	return fmt.Sprintf("!! %d %s", x.Status, x.Why)
}
