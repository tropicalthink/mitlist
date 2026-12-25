package handlers

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"sort"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/container"
	dbpkg "github.com/mitlist-app/mitlist/internal/db"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/scaledata"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// The scale harness (plans/064) measures the endpoints the app calls on open
// and in use against one household that has used mitlist for two years, among
// 300 small households. It drives the real handlers through the production
// middleware and records every statement they send with a pgx tracer.
//
//	MITLIST_SCALE=1 go test -run TestScaleHarness -count=1 -v ./internal/api/handlers/
//
// MITLIST_SCALE_N sets the requests per endpoint (default 21, run round-robin
// across endpoints so load drift hits all of them alike), MITLIST_SCALE_OUT a
// JSON report path, MITLIST_SCALE_ONLY the endpoints whose name contains it,
// MITLIST_SCALE_RESEED=1 forces a fresh seed (the seed is kept between runs
// otherwise).

// The households the harness measures live in internal/scaledata, shared with
// the route bench (cmd/api/speed_test.go).
var (
	scaleID   = scaledata.ID
	scaleSeed = scaledata.Household
)

// seedScaleData seeds the harness's households unless they are already there.
func seedScaleData(t *testing.T) {
	ctx := context.Background()
	var seeded bool
	require.NoError(t, testDB.QueryRow(ctx, "SELECT EXISTS (SELECT 1 FROM groups WHERE id = $1)", scaleID(2, 0)).Scan(&seeded))
	if seeded && os.Getenv("MITLIST_SCALE_RESEED") != "1" {
		t.Log("scale: reusing the seeded households")
		return
	}
	clearTables(t)
	conn, err := testDB.Acquire(ctx)
	require.NoError(t, err)
	defer conn.Release()
	tx, err := conn.Begin(ctx)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback(ctx) }()
	start := time.Now()
	for _, stmt := range scaleSeed {
		_, err := tx.Exec(ctx, stmt)
		require.NoError(t, err, "seed: %.120s", stmt)
	}
	require.NoError(t, tx.Commit(ctx))
	_, err = conn.Exec(ctx, "ANALYZE")
	require.NoError(t, err)
	t.Logf("scale: seeded in %s", time.Since(start).Round(time.Millisecond))
}

// stmtTrace is one statement a handler sent.
type stmtTrace struct {
	SQL  string
	Args []any
	Dur  time.Duration
	Rows int64
	Err  error
}

// scaleTracer records every statement sent through its pool.
type scaleTracer struct {
	mu   sync.Mutex
	recs []stmtTrace
}

type scaleTraceKey struct{}

type scaleTraceStart struct {
	sql   string
	args  []any
	start time.Time
}

func (s *scaleTracer) TraceQueryStart(ctx context.Context, _ *pgx.Conn, d pgx.TraceQueryStartData) context.Context {
	return context.WithValue(ctx, scaleTraceKey{}, &scaleTraceStart{sql: d.SQL, args: append([]any(nil), d.Args...), start: time.Now()})
}

func (s *scaleTracer) TraceQueryEnd(ctx context.Context, _ *pgx.Conn, d pgx.TraceQueryEndData) {
	st, _ := ctx.Value(scaleTraceKey{}).(*scaleTraceStart)
	if st == nil {
		return
	}
	s.add(stmtTrace{SQL: st.sql, Args: st.args, Dur: time.Since(st.start), Rows: d.CommandTag.RowsAffected(), Err: d.Err})
}

func (s *scaleTracer) TraceBatchStart(ctx context.Context, _ *pgx.Conn, _ pgx.TraceBatchStartData) context.Context {
	return ctx
}

func (s *scaleTracer) TraceBatchQuery(_ context.Context, _ *pgx.Conn, d pgx.TraceBatchQueryData) {
	s.add(stmtTrace{SQL: d.SQL, Args: append([]any(nil), d.Args...), Rows: d.CommandTag.RowsAffected(), Err: d.Err})
}

func (s *scaleTracer) TraceBatchEnd(context.Context, *pgx.Conn, pgx.TraceBatchEndData) {}

func (s *scaleTracer) add(r stmtTrace) {
	s.mu.Lock()
	s.recs = append(s.recs, r)
	s.mu.Unlock()
}

func (s *scaleTracer) take() []stmtTrace {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := s.recs
	s.recs = nil
	return out
}

// scaleRouter mounts the routes under test behind the production session
// middleware on a pool traced by tr (the per-user rate limit is left out: the
// harness sends more than a person would).
func scaleRouter(t *testing.T, tr *scaleTracer) (http.Handler, *container.Container) {
	// The pool is not closed: the SSE hub's LISTEN connection is held for the
	// life of the process, and Close would wait for it forever.
	cnt := container.New(testCfg, newTracedPool(t, tr), logger.New("test"))
	r := chi.NewRouter()
	r.Route("/api/v1", func(r chi.Router) {
		r.Use(middleware.AuthWithCredentials(cnt.JWT(), cnt.UserService(), cnt.IntegrationCredentialService()))
		r.Use(middleware.Idempotency(cnt.DB()))
		NewNotificationHandler(cnt.NotificationService()).RegisterRoutes(r)
		NewActivityHandler(cnt.ActivityService()).RegisterRoutes(r)
		NewHomeHandler(cnt.HomeService()).RegisterRoutes(r)
		NewWidgetHandler(cnt.WidgetService(), cnt.WidgetDeviceRepo()).RegisterRoutes(r)
		NewWeeklySummaryHandler(cnt.WeeklySummaryService()).RegisterRoutes(r)
		NewPinwallHandler(cnt.PinwallService()).RegisterRoutes(r)
		NewGroupHandler(cnt.GroupService()).RegisterRoutes(r)
		listHandler := NewListHandler(cnt.ListService(), cnt.FinanceService())
		listHandler.RegisterRoutes(r)
		NewListOpsHandler(listHandler, testCfg.APIPrefix+"/v1", cnt.DB(), middleware.Idempotency(cnt.DB())).RegisterRoutes(r)
		NewChoreHandler(cnt.ChoreService()).RegisterRoutes(r)
		NewFinanceHandler(cnt.FinanceService()).RegisterRoutes(r)
		NewCalendarHandler(cnt.CalendarService()).RegisterRoutes(r)
		NewGroceryHandler(cnt.GroceryService()).RegisterRoutes(r)
		NewMealPlanHandler(cnt.MealPlanService()).RegisterRoutes(r)
	})
	return r, cnt
}

// newTracedPool opens a pool on the test database whose statements tr records.
func newTracedPool(t *testing.T, tr *scaleTracer) *pgxpool.Pool {
	t.Helper()
	cfg, err := pgxpool.ParseConfig(testCfg.DatabaseURL)
	require.NoError(t, err)
	cfg.MaxConns = 10
	cfg.AfterConnect = dbpkg.RegisterTypes
	cfg.ConnConfig.Tracer = tr
	pool, err := pgxpool.NewWithConfig(context.Background(), cfg)
	require.NoError(t, err)
	return pool
}

type scaleEndpoint struct {
	name, method, path string
	body               func(round int) any
}

// scaleEndpoints are the requests the app sends on open and in use, as it
// sends them (limits and parameters from frontend/lib/services).
func scaleEndpoints(now time.Time) []scaleEndpoint {
	h := scaleID(2, 0).String()
	list1, list2 := scaleID(3, 1).String(), scaleID(3, 2).String()
	loc, _ := time.LoadLocation("Europe/Berlin")
	local := now.In(loc)
	midnight := time.Date(local.Year(), local.Month(), local.Day(), 0, 0, 0, 0, loc)
	monthStart := time.Date(local.Year(), local.Month(), 1, 0, 0, 0, 0, loc)
	cal := func(from, to time.Time) string {
		q := url.Values{"group_id": {h}, "from": {from.Format(time.RFC3339)}, "to": {to.Format(time.RFC3339)}, "include": {"external"}}
		return "/calendar?" + q.Encode()
	}
	ops := func(round int) any {
		var out []listOp
		for i := 0; i < 50; i++ {
			body, _ := json.Marshal(map[string]any{"name": fmt.Sprintf("added %d-%d", round, i), "quantity": 1})
			out = append(out, listOp{Method: "POST", Path: "/lists/" + list2 + "/items", IdempotencyKey: uuid.NewString(), Body: body})
		}
		for i := 0; i < 50; i++ {
			body, _ := json.Marshal(map[string]any{"checked": round%2 == 0})
			out = append(out, listOp{Method: "PATCH", Path: "/lists/" + list2 + "/items/" + "{{item" + strconv.Itoa(i%40) + "}}", IdempotencyKey: uuid.NewString(), Body: body})
		}
		return map[string]any{"ops": out}
	}
	return []scaleEndpoint{
		{name: "GET /groups", method: "GET", path: "/groups?limit=50&offset=0"},
		{name: "GET /groups/{id}/home", method: "GET", path: "/groups/" + h + "/home?date=" + local.Format("2006-01-02")},
		{name: "GET /lists", method: "GET", path: "/lists?group_id=" + h + "&limit=50&offset=0"},
		{name: "GET /lists/{id}/items", method: "GET", path: "/lists/" + list1 + "/items?limit=500&offset=0"},
		{name: "GET /expenses p1", method: "GET", path: "/expenses?group_id=" + h + "&limit=50&offset=0"},
		{name: "GET /expenses off700", method: "GET", path: "/expenses?group_id=" + h + "&limit=50&offset=700"},
		{name: "GET /finance/summary", method: "GET", path: "/finance/summary?group_id=" + h},
		{name: "GET /finance/settlements", method: "GET", path: "/finance/settlements?group_id=" + h + "&limit=50&offset=0"},
		{name: "GET /chores", method: "GET", path: "/chores?group_id=" + h + "&limit=50&offset=0"},
		{name: "GET /chores/current", method: "GET", path: "/chores/current?group_id=" + h + "&limit=100&offset=0"},
		{name: "GET /calendar month", method: "GET", path: cal(monthStart, monthStart.AddDate(0, 1, 0))},
		{name: "GET /calendar 366d", method: "GET", path: cal(midnight.AddDate(0, 0, -183), midnight.AddDate(0, 0, 183))},
		{name: "GET /pinwall/posts", method: "GET", path: "/pinwall/posts?group_id=" + h + "&limit=50&offset=0"},
		{name: "GET /activity", method: "GET", path: "/activity?group_id=" + h + "&limit=50"},
		{name: "GET /notifications", method: "GET", path: "/notifications?limit=50&offset=0"},
		{name: "GET /notifications/unread-count", method: "GET", path: "/notifications/unread-count"},
		{name: "GET /widget/snapshot", method: "GET", path: "/widget/snapshot"},
		{name: "GET /groups/{id}/weekly-summary", method: "GET", path: "/groups/" + h + "/weekly-summary?tz=Europe%2FBerlin"},
		{name: "GET grocery graph v0", method: "GET", path: "/groups/" + h + "/grocery/graph?since_version=0"},
		{name: "GET grocery graph v7490", method: "GET", path: "/groups/" + h + "/grocery/graph?since_version=7490"},
		{name: "POST /lists/ops x100", method: "POST", path: "/lists/ops", body: ops},
	}
}

type scaleResult struct {
	Name          string   `json:"name"`
	P50Ms         float64  `json:"p50_ms"`
	P95Ms         float64  `json:"p95_ms"`
	MinMs         float64  `json:"min_ms"`
	MaxMs         float64  `json:"max_ms"`
	Statements    int      `json:"statements"`
	StatementsMax int      `json:"statements_max"`
	Bytes         int      `json:"bytes"`
	Status        int      `json:"status"`
	SlowestSQL    string   `json:"slowest_sql"`
	SlowestP50Ms  float64  `json:"slowest_p50_ms"`
	SlowestRows   int64    `json:"slowest_rows"`
	Explain       string   `json:"explain"`
	SQL           []string `json:"sql"`
	durs          []time.Duration
	stmts         map[string][]stmtTrace
	counts        []int
}

func ms(d time.Duration) float64 { return float64(d.Microseconds()) / 1000 }

func quantile(ds []time.Duration, q float64) time.Duration {
	s := append([]time.Duration(nil), ds...)
	sort.Slice(s, func(i, j int) bool { return s[i] < s[j] })
	i := int(q*float64(len(s))+0.999999) - 1
	if i < 0 {
		i = 0
	}
	return s[i]
}

func TestScaleHarness(t *testing.T) {
	if os.Getenv("MITLIST_SCALE") != "1" {
		t.Skip("set MITLIST_SCALE=1 to run the scale harness")
	}
	if testDB == nil {
		t.Skip("test database not connected")
	}
	seedScaleData(t)
	ctx := context.Background()
	n := 21
	if v, err := strconv.Atoi(os.Getenv("MITLIST_SCALE_N")); err == nil && v > 0 {
		n = v
	}

	tr := &scaleTracer{}
	router, cnt := scaleRouter(t, tr)
	access, _, err := cnt.JWT().GenerateTokenPair(scaleID(1, 1).String(), nil)
	require.NoError(t, err)

	// Items an earlier run's list ops added go, so every run starts alike.
	_, err = testDB.Exec(ctx, "DELETE FROM list_items WHERE list_id = $1 AND name LIKE 'added %'", scaleID(3, 2))
	require.NoError(t, err)

	var list2Items []string
	rows, err := testDB.Query(ctx, "SELECT id FROM list_items WHERE list_id = $1 AND deleted_at IS NULL AND position < 40 ORDER BY position", scaleID(3, 2))
	require.NoError(t, err)
	for rows.Next() {
		var id uuid.UUID
		require.NoError(t, rows.Scan(&id))
		list2Items = append(list2Items, id.String())
	}
	require.NoError(t, rows.Err())
	require.Len(t, list2Items, 40)

	endpoints := scaleEndpoints(time.Now())
	results := runScale(t, router, tr, filterScale(endpoints), n, func(ep scaleEndpoint, round int) *http.Request {
		var body any
		if ep.body != nil {
			raw, _ := json.Marshal(ep.body(round))
			s := string(raw)
			for i, id := range list2Items {
				s = strings.ReplaceAll(s, "{{item"+strconv.Itoa(i)+"}}", id)
			}
			body = json.RawMessage(s)
		}
		return buildRequest(t, ep.method, "/api/v1"+ep.path, body, access)
	})
	reportScale(t, results, n, os.Getenv("MITLIST_SCALE_OUT"))
}

// filterScale keeps the endpoints whose name contains MITLIST_SCALE_ONLY.
func filterScale(endpoints []scaleEndpoint) []scaleEndpoint {
	only := os.Getenv("MITLIST_SCALE_ONLY")
	if only == "" {
		return endpoints
	}
	var kept []scaleEndpoint
	for _, ep := range endpoints {
		if strings.Contains(ep.name, only) {
			kept = append(kept, ep)
		}
	}
	return kept
}

// runScale sends every endpoint in two warm-up rounds (connections, prepared
// statements, caches), then n measured rounds, each round sending every
// endpoint once, and returns each one's times, statements and bytes with the
// plan of its slowest statement.
func runScale(t *testing.T, router http.Handler, tr *scaleTracer, endpoints []scaleEndpoint, n int, request func(ep scaleEndpoint, round int) *http.Request) []*scaleResult {
	ctx := context.Background()
	results := make([]*scaleResult, len(endpoints))
	for i, ep := range endpoints {
		results[i] = &scaleResult{Name: ep.name, stmts: map[string][]stmtTrace{}}
	}
	for round := 0; round < n+2; round++ {
		for i, ep := range endpoints {
			req := request(ep, round)
			rec := httptest.NewRecorder()
			tr.take()
			start := time.Now()
			router.ServeHTTP(rec, req)
			elapsed := time.Since(start)
			stmts := tr.take()
			require.Truef(t, rec.Code >= 200 && rec.Code < 300, "%s: %d %s", ep.name, rec.Code, rec.Body.String())
			if round < 2 {
				continue
			}
			r := results[i]
			r.durs = append(r.durs, elapsed)
			r.counts = append(r.counts, len(stmts))
			r.Bytes, r.Status = rec.Body.Len(), rec.Code
			for _, s := range stmts {
				r.stmts[s.SQL] = append(r.stmts[s.SQL], s)
			}
		}
	}

	for _, r := range results {
		r.P50Ms, r.P95Ms = ms(quantile(r.durs, 0.5)), ms(quantile(r.durs, 0.95))
		r.MinMs, r.MaxMs = ms(quantile(r.durs, 0)), ms(quantile(r.durs, 1))
		sort.Ints(r.counts)
		r.Statements, r.StatementsMax = r.counts[len(r.counts)/2], r.counts[len(r.counts)-1]
		var slowest string
		var slowestDur time.Duration
		for sql, occ := range r.stmts {
			ds := make([]time.Duration, len(occ))
			var sum time.Duration
			for i, o := range occ {
				ds[i] = o.Dur
				sum += o.Dur
			}
			d := quantile(ds, 0.5)
			r.SQL = append(r.SQL, fmt.Sprintf("x%d p50=%.2fms sum=%.1fms %s", len(occ), ms(d), ms(sum), strings.Join(strings.Fields(sql), " ")))
			if d > slowestDur && !isTxControl(sql) {
				slowest, slowestDur = sql, d
			}
		}
		sort.Strings(r.SQL)
		if slowest == "" {
			continue
		}
		last := r.stmts[slowest][len(r.stmts[slowest])-1]
		r.SlowestSQL = strings.Join(strings.Fields(slowest), " ")
		r.SlowestP50Ms, r.SlowestRows = ms(slowestDur), last.Rows
		r.Explain = explainAnalyze(ctx, slowest, last.Args)
	}
	return results
}

// reportScale logs the results as a table and writes them as JSON to out
// when it is set.
func reportScale(t *testing.T, results []*scaleResult, n int, out string) {
	var b strings.Builder
	fmt.Fprintf(&b, "\n%-40s %8s %8s %8s %8s %6s %8s %9s\n", "endpoint", "p50ms", "p95ms", "min", "max", "stmts", "bytes", "slow-ms")
	for _, r := range results {
		fmt.Fprintf(&b, "%-40s %8.2f %8.2f %8.2f %8.2f %6d %8d %9.2f\n", r.Name, r.P50Ms, r.P95Ms, r.MinMs, r.MaxMs, r.Statements, r.Bytes, r.SlowestP50Ms)
	}
	t.Log(b.String())
	if out != "" {
		raw, err := json.MarshalIndent(map[string]any{"n": n, "at": time.Now().UTC(), "results": results}, "", "  ")
		require.NoError(t, err)
		require.NoError(t, os.WriteFile(out, raw, 0o644))
	}
}

func isTxControl(sql string) bool {
	s := strings.ToLower(strings.TrimSpace(sql))
	return s == "begin" || s == "commit" || s == "rollback" || strings.HasPrefix(s, "begin ") || strings.HasPrefix(s, "savepoint") || strings.HasPrefix(s, "release")
}

// explainAnalyze runs EXPLAIN (ANALYZE, BUFFERS) of a traced statement in a
// transaction it rolls back, so a write is measured without being kept.
func explainAnalyze(ctx context.Context, sql string, args []any) string {
	if len(args) > 0 {
		if _, ok := args[0].(pgx.QueryExecMode); ok {
			args = args[1:]
		}
	}
	tx, err := testDB.Begin(ctx)
	if err != nil {
		return "explain: " + err.Error()
	}
	defer func() { _ = tx.Rollback(ctx) }()
	rows, err := tx.Query(ctx, "EXPLAIN (ANALYZE, BUFFERS) "+sql, args...)
	if err != nil {
		return "explain: " + err.Error()
	}
	defer rows.Close()
	var lines []string
	for rows.Next() {
		var line string
		if err := rows.Scan(&line); err != nil {
			return "explain: " + err.Error()
		}
		lines = append(lines, line)
	}
	if err := rows.Err(); err != nil {
		return "explain: " + err.Error()
	}
	return strings.Join(lines, "\n")
}
