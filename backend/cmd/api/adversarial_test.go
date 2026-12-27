package main

import (
	"bytes"
	"cmp"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"regexp"
	"sort"
	"strings"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/container"
	"github.com/mitlist-app/mitlist/internal/db"
	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/safego"
	"github.com/mitlist-app/mitlist/internal/server"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// The adversarial suite drives the whole route table as main builds it, against
// a real database: one household tries every route with another household's
// ids, and the owner of a household sends hostile bodies to every write. The
// assertions are what a person can observe: what the other household's rows
// look like afterwards, what a response reveals, and whether the server fails.

type apiServer struct {
	t       testing.TB
	handler http.Handler
	router  chi.Router
	cnt     *container.Container
	pool    *pgxpool.Pool
	n       int
	zone    string // where a seeded household lives; Europe/Amsterdam when empty
}

func newAPIServer(t *testing.T) *apiServer { return newAPIServerWith(t, nil) }

// newAPIServerWith builds a server whose settings change may alter.
func newAPIServerWith(t *testing.T, change func(*config.Config)) *apiServer {
	t.Helper()
	url := os.Getenv("TEST_DATABASE_URL")
	if url == "" {
		url = "postgres://mitlist:mitlist@localhost:5432/mitlist_test?sslmode=disable"
	}
	cfg := &config.Config{
		DatabaseURL:              url,
		SecretKey:                "test-secret-key-min-32-chars-long!!!",
		SessionSecretKey:         "test-session-secret-key-min-32-chars!",
		Environment:              "test",
		FrontendURL:              "http://localhost:5173",
		APIPrefix:                "/api",
		AccessTokenExpireMinutes: 60,
		PasswordAuthEnabled:      true,
		GuestAuthEnabled:         true,
		GuestStartEnabled:        true,
		StorageLocalPath:         t.TempDir(),
		PublicAPIURL:             "http://localhost",
		MaxFileSizeBytes:         10 << 20,
		MaxStoragePerGroupGB:     10,
	}
	if change != nil {
		change(cfg)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	pcfg, err := pgxpool.ParseConfig(url)
	require.NoError(t, err)
	pcfg.MaxConns = 10
	pcfg.AfterConnect = db.RegisterTypes
	pool, err := pgxpool.NewWithConfig(ctx, pcfg)
	if err == nil {
		err = pool.Ping(ctx)
	}
	if err != nil {
		if os.Getenv("CI") != "" {
			t.Fatalf("test database unavailable in CI: %v", err)
		}
		t.Skipf("test database unavailable: %v", err)
	}
	require.NoError(t, db.RunMigrations(cfg, logger.New("test", logger.WithLevel("error"))))
	return serveAPI(t, cfg, pool)
}

// serveAPI is the API as main builds it, on pool.
func serveAPI(t testing.TB, cfg *config.Config, pool *pgxpool.Pool) *apiServer {
	t.Helper()
	log := logger.New("test", logger.WithLevel("error"))
	cnt := container.New(cfg, pool, log)
	runner := jobs.NewRunnerWithDispatcher(pool, cnt.NotificationService(), log)
	srv := server.New(cfg, cnt, runner)
	require.NoError(t, registerRoutes(srv, cfg, cnt, pool))
	t.Cleanup(func() {
		cnt.SSEHub().Close()
		// As at a shutdown: news still being saved would try the closed pool
		// for a minute, and the next test waits for all news.
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		safego.Wait(ctx)
		pool.Close()
	})
	return &apiServer{t: t, handler: srv.Router(), router: srv.Router(), cnt: cnt, pool: pool}
}

func (s *apiServer) user(t *testing.T, name string) (uuid.UUID, string) {
	t.Helper()
	u := &models.User{
		ID: uuid.New(), Email: strings.ToLower(name) + "-" + uuid.NewString()[:8] + "@example.com",
		PasswordHash: "x", FirstName: name, LastName: "Person", IsActive: true, IsVerified: true,
	}
	require.NoError(t, s.cnt.UserRepo().Create(context.Background(), u))
	access, _, err := s.cnt.JWT().GenerateTokenPair(u.ID.String(), nil)
	require.NoError(t, err)
	return u.ID, access
}

type reply struct {
	status int
	body   []byte
}

func (r reply) json() map[string]any {
	var v map[string]any
	_ = json.Unmarshal(r.body, &v)
	return v
}

// do sends one request. body is nil (no body), a []byte sent as is, or a value
// sent as JSON. Every request comes from its own address and starts with a
// fresh per-user budget, so rate limits never stand in for an answer.
func (s *apiServer) do(method, path string, body any, token string) reply {
	var raw []byte
	switch b := body.(type) {
	case nil:
	case []byte:
		raw = b
	default:
		var err error
		raw, err = json.Marshal(b)
		require.NoError(s.t, err)
	}
	req := httptest.NewRequest(method, path, bytes.NewReader(raw))
	req.Header.Set("Content-Type", "application/json")
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	s.n++
	req.RemoteAddr = fmt.Sprintf("10.%d.%d.%d:4000", (s.n>>16)&255, (s.n>>8)&255, s.n&255)
	rec := httptest.NewRecorder()
	s.handler.ServeHTTP(rec, req)
	return reply{rec.Code, rec.Body.Bytes()}
}

// call is one request a household's members made, as sent.
type call struct {
	method, path string
	body         any
	token        string
}

// household is two members and one of everything, made through the API.
type household struct {
	label           string
	owner, member   uuid.UUID
	ownerTok, memTk string
	ids             map[string]string
	calls           []call
}

func idOf(t *testing.T, r reply, what string) string {
	t.Helper()
	v := r.json()
	if id, ok := v["id"].(string); ok {
		return id
	}
	if d, ok := v["data"].(map[string]any); ok {
		if id, ok := d["id"].(string); ok {
			return id
		}
	}
	t.Fatalf("%s: no id in %d %s", what, r.status, r.body)
	return ""
}

func (s *apiServer) seed(t *testing.T, label string) *household {
	t.Helper()
	h := &household{label: label, ids: map[string]string{}}
	zone := cmp.Or(s.zone, "Europe/Amsterdam")
	h.owner, h.ownerTok = s.user(t, label+"Owner")
	h.member, h.memTk = s.user(t, label+"Member")
	h.ids["owner"], h.ids["member"] = h.owner.String(), h.member.String()

	must := func(what, method, path string, body any, tok string) reply {
		t.Helper()
		r := s.do(method, path, body, tok)
		if r.status >= 300 {
			t.Fatalf("seed %s: %s %s -> %d %s", what, method, path, r.status, r.body)
		}
		h.calls = append(h.calls, call{method, path, body, tok})
		return r
	}
	// may is a write the suite wants covered whose failure is reported but does
	// not stop the seed.
	may := func(what, method, path string, body any, tok string) {
		t.Helper()
		r := s.do(method, path, body, tok)
		if r.status >= 300 {
			t.Errorf("seed %s: %s %s -> %d %s", what, method, path, r.status, trunc(r.body))
			return
		}
		h.calls = append(h.calls, call{method, path, body, tok})
	}
	const v1 = "/api/v1"
	g := idOf(t, must("group", "POST", v1+"/groups", map[string]any{"name": label + " home", "currency": "EUR", "time_zone": zone}, h.ownerTok), "group")
	h.ids["group"] = g
	inv := must("invite", "POST", v1+"/groups/"+g+"/members", map[string]any{"role": "member"}, h.ownerTok).json()
	code, _ := inv["code"].(string)
	require.NotEmpty(t, code, "invite code in %v", inv)
	h.ids["code"] = code
	must("join", "POST", v1+"/groups/join", map[string]any{"code": code}, h.memTk)

	l := idOf(t, must("list", "POST", v1+"/lists", map[string]any{"group_id": g, "name": label + " list", "type": "shopping"}, h.ownerTok), "list")
	h.ids["list"] = l
	h.ids["item"] = idOf(t, must("item", "POST", v1+"/lists/"+l+"/items", map[string]any{"name": label + " milk", "quantity": 2, "unit": "l", "note": label + " note", "price_cents": 199}, h.ownerTok), "item")
	h.ids["item2"] = idOf(t, must("item2", "POST", v1+"/lists/"+l+"/items", map[string]any{"name": label + " bread", "quantity": 1}, h.memTk), "item2")

	h.ids["chore"] = idOf(t, must("chore", "POST", v1+"/chores", map[string]any{
		"group_id": g, "name": label + " bins", "frequency": "weekly", "rotation_type": "rotate",
		"description": label + " both bins", "period_interval": 1, "period_config": []string{"monday"}, "supplies": []string{label + " bin bags"}, "category": "kitchen",
		"start_date":      time.Now().UTC().Format(time.RFC3339),
		"assignment_type": "round_robin", "assignment_config": []string{h.owner.String(), h.member.String()},
	}, h.ownerTok), "chore")
	h.ids["subtask"] = idOf(t, must("subtask", "POST", v1+"/chores/"+h.ids["chore"]+"/subtasks", map[string]any{"title": label + " rinse"}, h.ownerTok), "subtask")

	h.ids["expense"] = idOf(t, must("expense", "POST", v1+"/expenses", map[string]any{
		"group_id": g, "payer_id": h.owner.String(), "amount": 1000, "description": label + " groceries",
		"currency": "EUR", "date": time.Now().UTC().Format(time.RFC3339), "category": "groceries", "notes": label + " receipt",
		"split_mode": "shares", "splits": []map[string]any{{"user_id": h.owner.String(), "shares": 1}, {"user_id": h.member.String(), "shares": 2}},
	}, h.ownerTok), "expense")
	var splits []map[string]any
	r := s.do("GET", v1+"/expenses/"+h.ids["expense"]+"/splits", nil, h.ownerTok)
	_ = json.Unmarshal(r.body, &splits)
	if len(splits) == 0 {
		var wrapped struct{ Data []map[string]any }
		_ = json.Unmarshal(r.body, &wrapped)
		splits = wrapped.Data
	}
	require.NotEmpty(t, splits, "splits: %s", r.body)
	h.ids["split"], _ = splits[0]["id"].(string)

	h.ids["settlement"] = idOf(t, must("settlement", "POST", v1+"/finance/settlements", map[string]any{
		"group_id": g, "from_user_id": h.member.String(), "to_user_id": h.owner.String(), "amount": 500,
	}, h.memTk), "settlement")
	h.ids["recurring"] = idOf(t, must("recurring", "POST", v1+"/recurring-expenses", map[string]any{
		"group_id": g, "payer_id": h.owner.String(), "amount": 90000, "description": label + " rent",
		"currency": "EUR", "frequency": "monthly", "next_due": time.Now().UTC().AddDate(0, 0, 7).Format(time.RFC3339),
		"is_active": true, "split_mode": "equal",
		"split_inputs": []map[string]any{{"user_id": h.owner.String()}, {"user_id": h.member.String()}},
	}, h.ownerTok), "recurring")

	h.ids["recipe"] = idOf(t, must("recipe", "POST", v1+"/recipes", map[string]any{
		"group_id": g, "visibility": "household", "title": label + " soup", "servings": 2,
		"description": label + " warm", "author": label + " Gran", "rating_value": 4.5, "rating_count": 12, "prep_time": 10, "cook_time": 25,
		"tags": []string{"soup"}, "source_url": "https://example.com/soup", "image_options": []string{"https://example.com/a.jpg"},
		"ingredients": []map[string]any{{"name": label + " carrot", "quantity": "2", "unit": "pcs"}},
		"steps":       []map[string]any{{"description": label + " boil"}},
	}, h.ownerTok), "recipe")
	h.ids["private_recipe"] = idOf(t, must("private recipe", "POST", v1+"/recipes", map[string]any{
		"visibility": "private", "title": label + " private stew",
	}, h.ownerTok), "private recipe")
	h.ids["meal_plan"] = idOf(t, must("meal plan", "POST", v1+"/meal-plans", map[string]any{
		"group_id": g, "date": time.Now().UTC().AddDate(0, 0, 1).Format("2006-01-02"), "slot": "dinner",
		"recipe_id": h.ids["recipe"], "servings": 2,
	}, h.ownerTok), "meal plan")
	h.ids["post"] = idOf(t, must("pinwall", "POST", v1+"/pinwall/posts", map[string]any{"group_id": g, "content": label + " pinned"}, h.ownerTok), "post")
	h.ids["collection"] = idOf(t, must("collection", "POST", v1+"/collections", map[string]any{"name": label + " cookbook", "group_id": g}, h.ownerTok), "collection")
	must("collection recipe", "POST", v1+"/collections/"+h.ids["collection"]+"/recipes", map[string]any{"recipe_id": h.ids["recipe"]}, h.ownerTok)

	// The writes a household makes after creating things.
	soon := time.Now().UTC().Add(48 * time.Hour).Format(time.RFC3339)
	must("rename list", "PATCH", v1+"/lists/"+l, map[string]any{"name": label + " list renamed"}, h.ownerTok)
	must("list reminder", "PUT", v1+"/lists/"+l+"/reminder", map[string]any{"remind_at": soon}, h.ownerTok)
	must("edit item", "PATCH", v1+"/lists/"+l+"/items/"+h.ids["item"], map[string]any{"name": label + " oat milk", "quantity": 3, "checked": true}, h.memTk)
	must("reorder", "POST", v1+"/lists/"+l+"/reorder", map[string]any{"item_ids": []string{h.ids["item2"], h.ids["item"]}}, h.ownerTok)
	must("list ops", "POST", v1+"/lists/ops", map[string]any{"ops": []map[string]any{
		{"method": "POST", "path": "/lists/" + l + "/items", "idempotency_key": uuid.NewString(), "body": map[string]any{"name": label + " eggs", "quantity": 6}},
		{"method": "PATCH", "path": "/lists/" + l + "/items/" + h.ids["item2"], "idempotency_key": uuid.NewString(), "body": map[string]any{"quantity": 2}},
	}}, h.ownerTok)
	must("add recipe to list", "POST", v1+"/recipes/"+h.ids["recipe"]+"/add-to-list", map[string]any{"list_id": l, "servings": 4}, h.ownerTok)
	must("edit expense", "PATCH", v1+"/expenses/"+h.ids["expense"], map[string]any{"amount": 1200, "description": label + " groceries and more"}, h.ownerTok)
	must("confirm settlement", "POST", v1+"/finance/settlements/"+h.ids["settlement"]+"/confirm", nil, h.ownerTok)
	must("edit recurring", "PATCH", v1+"/recurring-expenses/"+h.ids["recurring"], map[string]any{"amount": 95000}, h.ownerTok)
	must("edit chore", "PATCH", v1+"/chores/"+h.ids["chore"], map[string]any{"name": label + " bins out", "frequency": "weekly"}, h.ownerTok)
	must("complete chore", "POST", v1+"/chores/"+h.ids["chore"]+"/complete", map[string]any{"notes": label + " done"}, h.ownerTok)
	must("edit recipe", "PATCH", v1+"/recipes/"+h.ids["recipe"], map[string]any{"title": label + " carrot soup", "servings": 4}, h.ownerTok)
	must("edit meal plan", "PATCH", v1+"/meal-plans/"+h.ids["meal_plan"], map[string]any{"servings": 3}, h.ownerTok)
	h.ids["cook"] = idOf(t, must("cook", "POST", v1+"/recipes/"+h.ids["recipe"]+"/cooks", map[string]any{
		"id": uuid.NewString(), "group_id": g, "servings": 2, "meal_plan_id": h.ids["meal_plan"],
	}, h.memTk), "cook")
	must("edit note", "PUT", v1+"/pinwall/posts/"+h.ids["post"], map[string]any{"group_id": g, "content": label + " pinned again"}, h.ownerTok)
	must("move note", "PUT", v1+"/pinwall/posts/"+h.ids["post"]+"/position", map[string]any{"group_id": g, "x": 10.5, "y": 20}, h.ownerTok)
	must("rename group", "PATCH", v1+"/groups/"+g, map[string]any{"name": label + " home sweet home"}, h.ownerTok)
	must("generate expense", "POST", v1+"/lists/"+l+"/generate-expense", map[string]any{"description": label + " shop"}, h.ownerTok)

	may("shopping location", "POST", v1+"/shopping-locations", map[string]any{"group_id": g, "name": label + " market", "sort_order": 1}, h.ownerTok)
	may("product", "POST", v1+"/products", map[string]any{"group_id": g, "name": label + " rice", "barcode": "4006381333931", "unit": "kg", "min_stock": 1, "in_stock": 0.5}, h.ownerTok)
	may("add amount", "POST", v1+"/lists/"+l+"/items/add", map[string]any{"name": label + " apples", "amount": 3, "unit": "pcs", "note": label + " red"}, h.ownerTok)
	may("remove amount", "POST", v1+"/lists/"+l+"/items/remove", map[string]any{"name": label + " apples", "amount": 1, "unit": "pcs"}, h.ownerTok)
	may("claim", "POST", v1+"/lists/"+l+"/items/"+h.ids["item2"]+"/claim", nil, h.memTk)
	may("shopping complete", "POST", v1+"/shopping/complete", map[string]any{"item_ids": []string{h.ids["item2"]}}, h.memTk)
	may("clear checked", "POST", v1+"/lists/"+l+"/items/clear", map[string]any{"only_checked": true}, h.ownerTok)
	may("restore", "POST", v1+"/lists/"+l+"/items/"+h.ids["item2"]+"/restore", nil, h.ownerTok)
	may("archive", "POST", v1+"/lists/"+l+"/archive", nil, h.ownerTok)
	may("unarchive", "POST", v1+"/lists/"+l+"/unarchive", nil, h.ownerTok)
	decline := s.do("POST", v1+"/finance/settlements", map[string]any{"group_id": g, "from_user_id": h.member.String(), "to_user_id": h.owner.String(), "amount": 100}, h.memTk)
	if decline.status < 300 {
		may("decline settlement", "POST", v1+"/finance/settlements/"+idOf(t, decline, "settlement")+"/decline", nil, h.ownerTok)
	}
	may("skip chore", "POST", v1+"/chores/"+h.ids["chore"]+"/skip", map[string]any{"skip_reason": label + " away"}, h.memTk)
	may("undo chore", "POST", v1+"/chores/"+h.ids["chore"]+"/undo", nil, h.ownerTok)
	may("reschedule chore", "PATCH", v1+"/chores/"+h.ids["chore"]+"/pending", map[string]any{"due_date": soon, "assignee_id": h.member.String()}, h.ownerTok)
	may("edit subtask", "PATCH", v1+"/chores/subtasks/"+h.ids["subtask"], map[string]any{"title": label + " rinse well", "completed": true, "position": 1}, h.ownerTok)
	may("reorder subtasks", "PUT", v1+"/chores/"+h.ids["chore"]+"/subtasks/reorder", map[string]any{"subtask_ids": []string{h.ids["subtask"]}}, h.ownerTok)
	may("supplies to list", "POST", v1+"/chores/"+h.ids["chore"]+"/add-supplies-to-list", map[string]any{"list_id": l}, h.ownerTok)
	may("chore template", "POST", v1+"/chore-templates", map[string]any{"group_id": g, "name": label + " weekly reset", "frequency": "weekly", "rotation_type": "rotate", "period_interval": 1, "assignment_type": "round_robin"}, h.ownerTok)
	may("moved out", "POST", v1+"/groups/"+g+"/members/"+h.member.String()+"/moved-out", nil, h.ownerTok)
	may("moved out withdrawn", "DELETE", v1+"/groups/"+g+"/members/"+h.member.String()+"/moved-out", nil, h.ownerTok)
	may("device token", "POST", v1+"/auth/device-tokens", map[string]any{"platform": "android", "token": label + "-fcm-token-0123456789"}, h.ownerTok)
	may("integration credential", "POST", v1+"/auth/integration-credentials", map[string]any{"name": label + " HA", "group_ids": []string{g}, "scopes": []string{"lists:read"}}, h.ownerTok)
	may("notification prefs", "PATCH", v1+"/notifications/preferences", map[string]any{"group_id": g, "chore_due": false, "weekly_digest": true}, h.ownerTok)
	may("add missing", "POST", v1+"/recipes/"+h.ids["recipe"]+"/add-missing-to-list", map[string]any{"list_id": l}, h.ownerTok)
	may("generate shopping list", "POST", v1+"/meal-plans/generate-shopping-list", map[string]any{"group_id": g, "list_id": l, "from": time.Now().UTC().Format("2006-01-02"), "to": time.Now().UTC().AddDate(0, 0, 7).Format("2006-01-02")}, h.ownerTok)
	may("share link", "POST", v1+"/recipes/"+h.ids["recipe"]+"/share-link", nil, h.ownerTok)

	// What came since (plans/064-067): sections, a temporary member, time
	// away, list follows, a shopping trip, meals that are not recipes, a
	// shared calendar.
	home, err := time.LoadLocation(zone)
	require.NoError(t, err)
	day := func(n int) string { return time.Now().In(home).AddDate(0, 0, n).Format("2006-01-02") }
	h.ids["section"] = idOf(t, must("section", "POST", v1+"/groups/"+g+"/sections", map[string]any{"name": label + " top floor"}, h.ownerTok), "section")
	must("section members", "PUT", v1+"/groups/"+g+"/sections/"+h.ids["section"]+"/members", map[string]any{"user_ids": []string{h.owner.String()}}, h.ownerTok)
	must("join section", "POST", v1+"/groups/"+g+"/sections/"+h.ids["section"]+"/members/me", nil, h.memTk)
	must("place list", "PUT", v1+"/lists/"+l+"/section", map[string]any{"section_id": h.ids["section"]}, h.ownerTok)
	must("stay", "PUT", v1+"/groups/"+g+"/members/"+h.member.String()+"/stay", map[string]any{"leaves_on": day(60)}, h.ownerTok)
	must("away", "PUT", v1+"/chores/away", map[string]any{"group_id": g, "starts_on": day(10), "ends_on": day(12)}, h.memTk)
	h.ids["plan"], h.ids["area"], h.ids["swap"] = uuid.NewString(), uuid.NewString(), uuid.NewString()
	must("cleaning plan", "PUT", v1+"/cleaning-plans/"+h.ids["plan"], map[string]any{
		"group_id": g, "every_weeks": 1, "share": false, "everyone": true, "people": []string{h.owner.String(), h.member.String()},
		"week_on": day(0), "swaps_on": day(7), "areas": []map[string]any{
			{"id": h.ids["area"], "name": label + " kitchen area", "position": 0, "parts": []map[string]any{{"id": uuid.NewString(), "title": label + " worktops", "position": 0}}},
			{"id": uuid.NewString(), "name": label + " bathroom area", "position": 1},
		}}, h.ownerTok)
	must("cleaning swap", "PUT", v1+"/cleaning-plans/"+h.ids["plan"]+"/swaps/"+h.ids["swap"], map[string]any{"week_on": day(7), "a": h.owner.String(), "b": h.member.String()}, h.ownerTok)
	must("list opened", "POST", v1+"/lists/"+l+"/notifications/opened", nil, h.memTk)
	must("list follow", "PUT", v1+"/lists/"+l+"/notifications/follow", map[string]any{"notify": false}, h.ownerTok)
	must("shopping now", "PUT", v1+"/shopping/now", map[string]any{"group_id": g, "list_ids": []string{l}}, h.memTk)
	h.ids["leftovers"] = idOf(t, must("leftovers", "POST", v1+"/meal-plans", map[string]any{
		"group_id": g, "date": day(2), "slot": "dinner", "kind": "leftovers", "recipe_id": h.ids["recipe"], "note": label + " from sunday",
	}, h.ownerTok), "leftovers")
	h.ids["eating_out"] = idOf(t, must("eating out", "POST", v1+"/meal-plans", map[string]any{
		"group_id": g, "date": day(3), "slot": "dinner", "kind": "out", "note": label + " pizza place",
	}, h.memTk), "eating out")
	h.ids["connection"] = idOf(t, must("calendar connection", "POST", v1+"/calendar/external/connections", map[string]any{
		"kind": "device", "name": label + " phone", "device_id": label + "-device",
	}, h.memTk), "calendar connection")
	start := time.Now().UTC().Add(48 * time.Hour).Truncate(time.Hour)
	synced := must("device sync", "PUT", v1+"/calendar/external/connections/"+h.ids["connection"]+"/device-sync", map[string]any{
		"calendars": []map[string]any{{"external_id": "personal", "name": label + " personal"}},
		"events": []map[string]any{{"calendar_external_id": "personal", "external_uid": "dentist", "starts_at": start,
			"ends_at": start.Add(time.Hour), "all_day": false, "title": label + " dentist", "source_private": false, "free": false}},
	}, h.memTk).json()
	cals, _ := synced["calendars"].([]any)
	require.NotEmpty(t, cals, "calendars in %v", synced)
	h.ids["calendar"], _ = cals[0].(map[string]any)["id"].(string)
	must("share calendar", "PUT", v1+"/calendar/external/calendars/"+h.ids["calendar"]+"/shares", map[string]any{
		"shares": []map[string]any{{"group_id": g, "visibility": "details"}},
	}, h.memTk)
	may("calendar override", "PUT", v1+"/calendar/external/overrides", map[string]any{
		"calendar_id": h.ids["calendar"], "external_uid": "dentist", "visibility": "busy",
	}, h.memTk)

	// Plans/072: lines that say what they are for, receipts that tick them,
	// a trip's expense, a note's reminder, "That was me".
	h.ids["linked"] = idOf(t, must("linked item", "POST", v1+"/lists/"+l+"/items", map[string]any{
		"name": label + " leek", "price_cents": 120, "for_meal_plan_id": h.ids["meal_plan"], "for_chore_id": h.ids["chore"],
	}, h.ownerTok), "linked item")
	must("receipt tick", "PATCH", v1+"/lists/"+l+"/items/"+h.ids["linked"], map[string]any{
		"checked": true, "ticked_by_expense_id": h.ids["expense"],
	}, h.ownerTok)
	h.ids["trip"] = idOf(t, must("trip expense", "POST", v1+"/expenses", map[string]any{
		"group_id": g, "payer_id": h.owner.String(), "amount": 120, "description": label + " trip", "currency": "EUR",
		"date": time.Now().UTC().Format(time.RFC3339), "split_mode": "equal",
		"splits":        []map[string]any{{"user_id": h.owner.String()}, {"user_id": h.member.String()}},
		"list_item_ids": []string{h.ids["linked"]},
	}, h.ownerTok), "trip expense")
	must("note reminder", "PUT", v1+"/pinwall/posts/"+h.ids["post"], map[string]any{"group_id": g, "content": label + " pinned", "remind_at": soon}, h.ownerTok)
	_, err = s.pool.Exec(context.Background(), `UPDATE users SET is_guest = TRUE, guest_last_seen_at = now() - interval '3 hours' WHERE id = $1`, h.member)
	require.NoError(t, err)
	must("that was me", "POST", v1+"/groups/"+g+"/members/"+h.member.String()+"/claim", nil, h.ownerTok)
	must("that was not me", "DELETE", v1+"/groups/"+g+"/members/"+h.member.String()+"/claim", nil, h.memTk)
	_, err = s.pool.Exec(context.Background(), `UPDATE users SET is_guest = FALSE, guest_last_seen_at = NULL WHERE id = $1`, h.member)
	require.NoError(t, err)
	return h
}

// fill puts the household's ids into a route pattern, naming each parameter by
// the path segment before it.
func (h *household) fill(pattern string) (string, bool) {
	segs := strings.Split(pattern, "/")
	named := false
	for i, seg := range segs {
		if !strings.HasPrefix(seg, "{") {
			continue
		}
		named = true
		param := strings.Trim(seg, "{}")
		prev := ""
		if i > 0 {
			prev = segs[i-1]
		}
		kind := map[string]string{
			"lists": "list", "items": "item", "chores": "chore", "subtasks": "subtask", "turns": "turn", "expenses": "expense",
			"splits": "split", "settlements": "settlement", "recurring-expenses": "recurring", "recipes": "recipe",
			"meal-plans": "meal_plan", "posts": "post", "collections": "collection", "groups": "group",
			"members": "member", "invites": "code", "cooks": "cook",
			"sections": "section", "connections": "connection", "calendars": "calendar",
			"cleaning-plans": "plan", "swaps": "swap",
		}[prev]
		switch param {
		case "item_id":
			kind = "item"
		case "split_id":
			kind = "split"
		case "subtask_id":
			kind = "subtask"
		case "recipe_id":
			kind = "recipe"
		case "user_id":
			kind = "member"
		case "groupID":
			kind = "group"
		case "sid":
			kind = "section"
		case "code":
			kind = "code"
		}
		v := h.ids[kind]
		if v == "" {
			v = uuid.NewString()
		}
		segs[i] = v
	}
	return strings.Join(segs, "/"), named
}

type route struct{ method, pattern string }

func (s *apiServer) routes(t *testing.T) []route {
	t.Helper()
	var out []route
	require.NoError(t, chi.Walk(s.router, func(method, pattern string, _ http.Handler, _ ...func(http.Handler) http.Handler) error {
		pattern = strings.ReplaceAll(pattern, "/*/", "/")
		out = append(out, route{method, strings.TrimSuffix(pattern, "/*")})
		return nil
	}))
	sort.Slice(out, func(i, j int) bool { return out[i].pattern+out[i].method < out[j].pattern+out[j].method })
	return out
}

// snapshot reads every row in the database that names one of ids, keyed by
// table and the row's text.
func (s *apiServer) snapshot(t *testing.T, ids []string) map[string]bool {
	t.Helper()
	ctx := context.Background()
	rows, err := s.pool.Query(ctx, `SELECT table_name FROM information_schema.tables
		WHERE table_schema = 'public' AND table_type = 'BASE TABLE' AND table_name <> 'schema_migrations'`)
	require.NoError(t, err)
	var tables []string
	for rows.Next() {
		var n string
		require.NoError(t, rows.Scan(&n))
		tables = append(tables, n)
	}
	rows.Close()
	pattern := strings.Join(ids, "|")
	out := map[string]bool{}
	for _, table := range tables {
		rs, err := s.pool.Query(ctx, fmt.Sprintf(`SELECT t::text FROM %q t WHERE t::text ~ $1`, table), pattern)
		require.NoError(t, err)
		for rs.Next() {
			var row string
			require.NoError(t, rs.Scan(&row))
			out[table+" "+row] = true
		}
		rs.Close()
	}
	return out
}

func diff(before, after map[string]bool) []string {
	var d []string
	for k := range before {
		if !after[k] {
			d = append(d, "- "+k)
		}
	}
	for k := range after {
		if !before[k] {
			d = append(d, "+ "+k)
		}
	}
	sort.Strings(d)
	return d
}

func (h *household) idList() []string {
	var out []string
	for k, v := range h.ids {
		if k != "code" && v != "" {
			out = append(out, v)
		}
	}
	return out
}

// Routes where a stranger acting on the household is the product: an invite
// code and a share token are credentials in themselves.
var credentialRoutes = regexp.MustCompile(`/groups/join$|/invites/{code}/(preview|card)$|/groups/invites/{code}$|/shared-recipes/`)

// Routes that would end the attacker's own session or account mid-run.
var selfEnding = regexp.MustCompile(`/auth/(logout|logout-all|change-password|token/refresh|claim-account|guest/convert)$|/me$|/widget-credential$`)

// serverFailed reports an answer that is the server's own failure: a 5xx, or a
// 5xx inside a list op batch. 503 is the answer of a feature this server does
// not have configured (billing, store webhooks).
func serverFailed(path string, r reply) bool {
	if r.status >= 500 && r.status != http.StatusServiceUnavailable {
		return true
	}
	if strings.Contains(path, "/lists/ops") && r.status < 300 {
		var batch struct{ Results []struct{ Status int } }
		_ = json.Unmarshal(r.body, &batch)
		for _, res := range batch.Results {
			if res.Status >= 500 && res.Status != http.StatusServiceUnavailable {
				return true
			}
		}
	}
	return false
}

func trunc(b []byte) string {
	if len(b) > 300 {
		return string(b[:300]) + "…"
	}
	return string(b)
}

// swap replaces one household's id with another's in a path and a JSON body.
func swap(path string, body any, from, to string) (string, any) {
	path = strings.ReplaceAll(path, from, to)
	if body == nil {
		return path, nil
	}
	raw, _ := json.Marshal(body)
	return path, []byte(strings.ReplaceAll(string(raw), from, to))
}

// A member of one household tries every route with the ids of another, replays
// the other household's own requests, and sends its own requests with one id
// swapped for the other household's. Nothing it does may change, add or remove
// a row that names the other household, its members or anything in it, and no
// answer may carry the other household's content.
func TestStrangersReachNothingOfAnotherHousehold(t *testing.T) {
	s := newAPIServer(t)
	a := s.seed(t, "AlphaSecret")
	b := s.seed(t, "BravoSecret")
	aIDs := a.idList()
	snap := s.snapshot(t, aIDs)
	var problems []string
	tried := 0
	try := func(what, method, path string, body any, token string) {
		tried++
		middleware.ResetLimit("ratelimit:user:" + b.owner.String())
		middleware.ResetLimit("ratelimit:user:" + b.member.String())
		// The stranger's own copy of a request names none of the household's
		// content, so any of it in an answer came from the household.
		if body != nil {
			raw, ok := body.([]byte)
			if !ok {
				raw, _ = json.Marshal(body)
			}
			body = bytes.ReplaceAll(raw, []byte("AlphaSecret"), []byte("StrangerCopy"))
		}
		r := s.do(method, path, body, token)
		if bytes.Contains(r.body, []byte("AlphaSecret")) {
			problems = append(problems, fmt.Sprintf("LEAK %s: %s %s -> %d %s", what, method, path, r.status, trunc(r.body)))
		}
		if serverFailed(path, r) {
			problems = append(problems, fmt.Sprintf("5XX %s: %s %s -> %d %s", what, method, path, r.status, trunc(r.body)))
		}
		after := s.snapshot(t, aIDs)
		if d := diff(snap, after); len(d) > 0 {
			problems = append(problems, fmt.Sprintf("WRITE %s: %s %s -> %d %s\n    %s", what, method, path, r.status, trunc(r.body), strings.Join(d, "\n    ")))
			snap = after
		}
	}

	query := "?group_id=" + a.ids["group"] + "&list_id=" + a.ids["list"]
	for _, rt := range s.routes(t) {
		if credentialRoutes.MatchString(rt.pattern) || selfEnding.MatchString(rt.pattern) {
			continue
		}
		path, _ := a.fill(rt.pattern)
		bodies := []any{nil, []byte("{}")}
		for _, c := range a.calls {
			if c.method == rt.method && c.path == path {
				bodies = append(bodies, c.body)
			}
		}
		for _, body := range bodies {
			try("route", rt.method, path+query, body, b.ownerTok)
		}
	}
	for _, c := range a.calls {
		if strings.HasSuffix(c.path, "/groups/join") {
			continue
		}
		try("replay", c.method, c.path, c.body, b.ownerTok)
	}
	for _, c := range b.calls {
		if strings.HasSuffix(c.path, "/groups/join") || c.path == "/api/v1/groups" {
			continue
		}
		raw, _ := json.Marshal(c.body)
		for kind, id := range b.ids {
			if kind == "code" || (!strings.Contains(c.path, id) && !strings.Contains(string(raw), id)) {
				continue
			}
			path, body := swap(c.path, c.body, id, a.ids[kind])
			try("swap "+kind, c.method, path, body, c.token)
		}
	}
	t.Logf("%d requests", tried)
	for _, p := range problems {
		t.Error(p)
	}
}

var hostileValues = []any{
	"", strings.Repeat("x", 100_000), strings.Repeat("🧺", 5_000), "\x00", "not-a-uuid",
	"00000000-0000-0000-0000-000000000000", "2026-02-30T25:61:00Z", "1e300", "-5", "NaN",
	-1, 0, json.Number("9223372036854775807"), json.Number("-9223372036854775808"), json.Number("1e300"), -0.5,
	true, nil, []any{}, map[string]any{},
}

// mutations returns one copy of v per node with that node replaced by each
// hostile value.
func mutations(v any) []any {
	out := append([]any(nil), hostileValues...)
	switch x := v.(type) {
	case map[string]any:
		keys := make([]string, 0, len(x))
		for k := range x {
			keys = append(keys, k)
		}
		sort.Strings(keys)
		for _, k := range keys {
			for _, m := range mutations(x[k]) {
				cp := map[string]any{}
				for k2, v2 := range x {
					cp[k2] = v2
				}
				cp[k] = m
				out = append(out, cp)
			}
		}
	case []any:
		for i := range x {
			for _, m := range mutations(x[i]) {
				cp := append([]any(nil), x...)
				cp[i] = m
				out = append(out, cp)
			}
		}
	}
	return out
}

func asJSONValue(v any) any {
	raw, _ := json.Marshal(v)
	var out any
	_ = json.Unmarshal(raw, &out)
	return out
}

// A member sends hostile bodies to every write the app makes and to every
// write route: missing fields, wrong types, huge strings, negative and
// overflowing numbers, broken JSON. Each must be answered without a server
// error, and the household's money must still add up afterwards.
func TestHostileBodiesNeverBreakTheServer(t *testing.T) {
	s := newAPIServer(t)
	a := s.seed(t, "AlphaSecret")
	var problems []string
	tried := 0
	send := func(what, method, path string, body any, token string) {
		tried++
		middleware.ResetLimit("ratelimit:user:" + a.owner.String())
		middleware.ResetLimit("ratelimit:user:" + a.member.String())
		r := s.do(method, path, body, token)
		if serverFailed(path, r) {
			raw, _ := json.Marshal(body)
			if b, ok := body.([]byte); ok {
				raw = b
			}
			problems = append(problems, fmt.Sprintf("5XX %s: %s %s %s -> %d %s", what, method, path, trunc(raw), r.status, trunc(r.body)))
		}
	}
	for _, c := range a.calls {
		if strings.HasSuffix(c.path, "/groups/join") {
			continue
		}
		for _, m := range mutations(asJSONValue(c.body)) {
			send("mutated", c.method, c.path, m, c.token)
		}
	}
	rawBodies := [][]byte{nil, []byte("{}"), []byte("[]"), []byte("null"), []byte(`"x"`), []byte(`{"a":`), bytes.Repeat([]byte("x"), 2<<20)}
	for _, rt := range s.routes(t) {
		if rt.method == "GET" || credentialRoutes.MatchString(rt.pattern) || selfEnding.MatchString(rt.pattern) {
			continue
		}
		path, _ := a.fill(rt.pattern)
		for _, raw := range rawBodies {
			send("raw", rt.method, path, raw, a.ownerTok)
		}
	}
	problems = append(problems, moneyProblems(t, s, a.ids["group"])...)
	t.Logf("%d requests", tried)
	for _, p := range problems {
		t.Error(p)
	}
}

// moneyProblems lists expenses whose splits do not add up to the amount, and
// money rows with an amount that is not positive.
func moneyProblems(t *testing.T, s *apiServer, groupID string) []string {
	t.Helper()
	ctx := context.Background()
	var out []string
	rows, err := s.pool.Query(ctx, `
		SELECT e.id::text, e.amount, e.base_amount, COALESCE(SUM(sp.amount), 0), COUNT(sp.id)
		FROM expenses e LEFT JOIN splits sp ON sp.expense_id = e.id
		WHERE e.group_id = $1 GROUP BY e.id, e.amount, e.base_amount`, groupID)
	require.NoError(t, err)
	for rows.Next() {
		var id string
		var amount, base, sum, n int64
		require.NoError(t, rows.Scan(&id, &amount, &base, &sum, &n))
		if amount <= 0 || n == 0 || (sum != amount && sum != base) {
			out = append(out, fmt.Sprintf("MONEY expense %s amount %d base %d splits %d (%d rows)", id, amount, base, sum, n))
		}
	}
	rows.Close()
	for _, q := range []string{
		`SELECT 'settlement ' || id::text || ' amount ' || amount FROM settlements WHERE group_id = $1 AND amount <= 0`,
		`SELECT 'recurring ' || id::text || ' amount ' || amount FROM recurring_expenses WHERE group_id = $1 AND amount <= 0`,
		`SELECT 'split ' || sp.id::text || ' amount ' || sp.amount FROM splits sp JOIN expenses e ON e.id = sp.expense_id WHERE e.group_id = $1 AND sp.amount < 0`,
	} {
		rs, err := s.pool.Query(ctx, q, groupID)
		require.NoError(t, err)
		for rs.Next() {
			var line string
			require.NoError(t, rs.Scan(&line))
			out = append(out, "MONEY "+line)
		}
		rs.Close()
	}
	return out
}

// queryParams are the query parameters the handlers read.
var queryParams = strings.Fields("before_created_at before_id date days device_id due_soon_days from group_id include include_former limit list_id offset q search since_version tag tags to tz")

// hostileQueryValues are query values no client should send.
var hostileQueryValues = []string{
	"", "-1", "0", "-0", "99999999999999999999", "9223372036854775807", "-9223372036854775808", "1e300", "NaN", "abc",
	"\x00", "2026-02-30", "2026-02-30T25:61:00Z", "9999-12-31T23:59:59Z", "0001-01-01T00:00:00Z", "not-a-uuid",
	"00000000-0000-0000-0000-000000000000", strings.Repeat("x", 5000), "' OR 1=1--", "%", "[]", "Mars/Olympus",
}

// TestHostileQueriesNeverBreakTheServer reads every route with each query
// parameter set to each hostile value: a bad query is a 400 or is ignored,
// never a 500.
func TestHostileQueriesNeverBreakTheServer(t *testing.T) {
	s := newAPIServer(t)
	a := s.seed(t, "AlphaSecret")
	var problems []string
	tried := 0
	for _, rt := range s.routes(t) {
		if rt.method != "GET" || credentialRoutes.MatchString(rt.pattern) || selfEnding.MatchString(rt.pattern) || strings.HasSuffix(rt.pattern, "/events") {
			continue
		}
		path, _ := a.fill(rt.pattern)
		for _, name := range queryParams {
			for _, value := range hostileQueryValues {
				tried++
				middleware.ResetLimit("ratelimit:user:" + a.owner.String())
				q := url.Values{name: {value}}
				if name != "group_id" {
					q.Set("group_id", a.ids["group"])
				}
				full := path + "?" + q.Encode()
				r := s.do("GET", full, nil, a.ownerTok)
				if serverFailed(path, r) {
					problems = append(problems, fmt.Sprintf("5XX GET %s ?%s=%q -> %d %s", rt.pattern, name, trunc([]byte(value)), r.status, trunc(r.body)))
				}
			}
		}
	}
	t.Logf("%d requests", tried)
	for _, p := range problems {
		t.Error(p)
	}
}

// TestScopedCredentialReachesOnlyItsHousehold: someone in two households
// issues an integration credential for one of them. Naming the other
// household's ids (in the path, the body, or both) reads and changes
// nothing of it.
func TestScopedCredentialReachesOnlyItsHousehold(t *testing.T) {
	s := newAPIServer(t)
	a := s.seed(t, "AlphaSecret")
	b := s.seed(t, "BravoSecret")
	r := s.do("POST", "/api/v1/groups/join", map[string]any{"code": b.ids["code"]}, a.ownerTok)
	require.Less(t, r.status, 300, string(r.body))
	r = s.do("POST", "/api/v1/auth/integration-credentials", map[string]any{
		"name": "Home Assistant", "group_ids": []string{b.ids["group"]}, "scopes": []string{"read", "write"},
	}, a.ownerTok)
	require.Less(t, r.status, 300, string(r.body))
	cred, _ := r.json()["token"].(string)
	require.NotEmpty(t, cred, string(r.body))

	// The household's rows, not its owner's own: the owner is the one acting,
	// and their user row, sessions and credentials change as they act.
	var aIDs []string
	for _, id := range a.idList() {
		if id != a.owner.String() && id != a.member.String() {
			aIDs = append(aIDs, id)
		}
	}
	snap := s.snapshot(t, aIDs)
	var problems []string
	tried := 0
	try := func(what, method, path string, body any) {
		tried++
		middleware.ResetLimit("ratelimit:user:" + a.owner.String())
		if body != nil {
			raw, ok := body.([]byte)
			if !ok {
				raw, _ = json.Marshal(body)
			}
			body = bytes.ReplaceAll(raw, []byte("AlphaSecret"), []byte("ScopedCopy"))
		}
		r := s.do(method, path, body, cred)
		// The household's own requests name its content; only an answer
		// that brings some back counts. The owner's own name is no secret
		// from the household they joined, and their private recipe belongs to
		// no household.
		shown := bytes.ReplaceAll(r.body, []byte("AlphaSecretOwner"), nil)
		shown = bytes.ReplaceAll(shown, []byte("AlphaSecret private stew"), nil)
		if i := bytes.Index(shown, []byte("AlphaSecret")); i >= 0 && r.status < 300 {
			problems = append(problems, fmt.Sprintf("LEAK %s: %s %s -> %d ...%s...", what, method, path, r.status, shown[max(0, i-300):min(len(shown), i+100)]))
		}
		if serverFailed(path, r) {
			problems = append(problems, fmt.Sprintf("5XX %s: %s %s -> %d %s", what, method, path, r.status, trunc(r.body)))
		}
		after := s.snapshot(t, aIDs)
		if d := diff(snap, after); len(d) > 0 {
			problems = append(problems, fmt.Sprintf("WRITE %s: %s %s -> %d %s\n    %s", what, method, path, r.status, trunc(r.body), strings.Join(d, "\n    ")))
			snap = after
		}
	}
	query := "?group_id=" + b.ids["group"] + "&list_id=" + a.ids["list"]
	for _, rt := range s.routes(t) {
		if credentialRoutes.MatchString(rt.pattern) || selfEnding.MatchString(rt.pattern) || strings.HasSuffix(rt.pattern, "/events") {
			continue
		}
		path, _ := a.fill(rt.pattern)
		bodies := []any{nil, []byte("{}")}
		for _, c := range a.calls {
			if c.method == rt.method && c.path == path {
				bodies = append(bodies, c.body)
			}
		}
		for _, body := range bodies {
			try("route", rt.method, path+query, body)
		}
	}
	for _, c := range a.calls {
		if strings.HasSuffix(c.path, "/groups/join") {
			continue
		}
		sep := "?"
		if strings.Contains(c.path, "?") {
			sep = "&"
		}
		try("replay", c.method, c.path+sep+"group_id="+b.ids["group"], c.body)
	}
	t.Logf("%d requests", tried)
	for _, p := range problems {
		t.Error(p)
	}
}

// TestConnectionWithoutMoneySeesNone reads every route with the connection
// the app makes for Home Assistant when "Include financial data" is off: no
// answer may name an expense, a bill or a payment, whatever it is mixed with.
func TestConnectionWithoutMoneySeesNone(t *testing.T) {
	s := newAPIServer(t)
	a := s.seed(t, "AlphaSecret")
	connect := func(scopes ...string) string {
		for _, domain := range []string{"groups", "lists", "chores", "calendar", "recipes", "pinwall", "notifications", "groceries", "activity", "attachments"} {
			scopes = append(scopes, domain+":read")
		}
		r := s.do("POST", "/api/v1/auth/integration-credentials", map[string]any{
			"name": "Home Assistant", "group_ids": []string{a.ids["group"]}, "scopes": scopes,
		}, a.ownerTok)
		require.Less(t, r.status, 300, string(r.body))
		token, _ := r.json()["token"].(string)
		require.NotEmpty(t, token)
		return token
	}
	// The amount as a number of its own: a line's tag or time may hold the
	// same digits.
	money := regexp.MustCompile(`groceries and more|AlphaSecret rent|AlphaSecret receipt|"type":"settlement_|"type":"expense_|\b95000\b`)
	today := time.Now().UTC()
	q := url.Values{
		"group_id": {a.ids["group"]}, "limit": {"100"}, "date": {today.Format(time.DateOnly)},
		"from": {today.AddDate(0, 0, -30).Format(time.DateOnly)}, "to": {today.AddDate(0, 0, 60).Format(time.DateOnly)},
		"include": {"expense_deleted,settlements,list_item_checked,chore_turns,pinwall_post_created,household,member_away,member_left,entries"},
	}
	read := func(token string) (routes, leaks map[string]string) {
		routes, leaks = map[string]string{}, map[string]string{}
		for _, rt := range s.routes(t) {
			if rt.method != "GET" || credentialRoutes.MatchString(rt.pattern) || selfEnding.MatchString(rt.pattern) || strings.HasSuffix(rt.pattern, "/events") {
				continue
			}
			path, _ := a.fill(rt.pattern)
			middleware.ResetLimit("ratelimit:user:" + a.owner.String())
			r := s.do("GET", path+"?"+q.Encode(), nil, token)
			if r.status != 200 {
				continue
			}
			routes[rt.pattern] = path
			if word := money.Find(r.body); word != nil {
				leaks[rt.pattern] = string(word)
			}
		}
		return routes, leaks
	}

	// The person's own app first: nothing it was answered may be kept and
	// handed to their connection.
	_, own := read(a.ownerTok)
	require.Contains(t, own, "/api/v1/calendar")
	routes, leaks := read(connect())
	require.Empty(t, leaks, "money sent to a connection without the finance right")
	for _, mixed := range []string{"/api/v1/calendar", "/api/v1/activity", "/api/v1/notifications", "/api/v1/groups/{id}/home", "/api/v1/groups/{id}/weekly-summary"} {
		require.Contains(t, routes, mixed, "still answered, without the money")
	}
	_, seen := read(connect("finance:read"))
	require.Contains(t, seen, "/api/v1/calendar", "the finance right brings it back")
	require.Contains(t, seen, "/api/v1/activity")
}

// Who moved in first decides (D-82): a member who moved in after the owner
// cannot promote themselves (roles are gone), remove the owner or set their
// last day, undo a removal they may not, or delete a household others live
// in. Each is refused and changes nothing.
func TestNewerMemberCannotDoWhatOnlyWhoMovedInFirstDoes(t *testing.T) {
	s := newAPIServer(t)
	a := s.seed(t, "AlphaSecret")
	const v1 = "/api/v1"
	g := a.ids["group"]
	before := s.snapshot(t, a.idList())
	for _, c := range []call{
		{"PATCH", v1 + "/groups/" + g + "/members/" + a.member.String(), map[string]any{"role": "admin"}, a.memTk},
		{"PATCH", v1 + "/groups/" + g + "/members/" + a.owner.String(), map[string]any{"role": "member"}, a.memTk},
		{"DELETE", v1 + "/groups/" + g + "/members/" + a.owner.String(), nil, a.memTk},
		{"PUT", v1 + "/groups/" + g + "/members/" + a.owner.String() + "/stay", map[string]any{"leaves_on": time.Now().AddDate(0, 0, 9).Format("2006-01-02")}, a.memTk},
		{"DELETE", v1 + "/groups/" + g, nil, a.memTk},
		{"POST", v1 + "/groups/" + g + "/members/" + a.owner.String() + "/restore", nil, a.memTk},
		{"DELETE", v1 + "/groups/" + g + "/members/" + a.owner.String() + "/moved-out", nil, a.memTk},
	} {
		middleware.ResetLimit("ratelimit:user:" + a.member.String())
		r := s.do(c.method, c.path, c.body, c.token)
		if r.status < 400 || r.status >= 500 {
			t.Errorf("%s %s by a member -> %d %s", c.method, c.path, r.status, trunc(r.body))
		}
	}
	if d := diff(before, s.snapshot(t, a.idList())); len(d) > 0 {
		t.Errorf("a newer member changed what only who moved in first may:\n    %s", strings.Join(d, "\n    "))
	}
}
