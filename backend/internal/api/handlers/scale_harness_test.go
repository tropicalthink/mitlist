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

// scaleID builds the harness's fixed ids: kind 1 users, 2 households, 3
// lists, 4 canonical items, 5 chores, 6 recipes, 7 expenses, 8 chore turns.
func scaleID(kind, n int) uuid.UUID {
	return uuid.MustParse(fmt.Sprintf("5ca1e000-%04x-4000-8000-%012x", kind, n))
}

var scaleSeed = []string{
	"SELECT setseed(0.064)",
	"CREATE FUNCTION pg_temp.sid(kind int, n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT ('5ca1e000-' || lpad(to_hex(kind), 4, '0') || '-4000-8000-' || lpad(to_hex(n), 12, '0'))::uuid $$",
	"CREATE FUNCTION pg_temp.w(n int) RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT (ARRAY['milk','bread','eggs','butter','cheese','apples','bananas','tomatoes','onions','garlic','rice','pasta','coffee','tea','yogurt','chicken','salmon','spinach','carrots','potatoes','oats','honey','flour','sugar','salt','pepper','lemons','limes','cucumber','lettuce','tofu','beans','lentils','peas','corn','olive oil','vinegar','soap','paper towels','toothpaste'])[1 + (n % 40)] $$",
	"CREATE FUNCTION pg_temp.at(span_days int, i int, total int) RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT now() - make_interval(days => span_days) + (make_interval(days => span_days) * i / total) $$",

	// 604 people: 1-4 live in household 0 (H), each also in two of households
	// 1-8; households 1-300 have two members of their own.
	"INSERT INTO users (id, email, password_hash, first_name, last_name, is_active, is_verified, created_at, updated_at, time_zone, language) SELECT pg_temp.sid(1, n), 'scale-' || n || '@example.com', 'x', 'Member' || n, 'Scale', true, true, now() - interval '760 days', now(), 'Europe/Berlin', 'en' FROM generate_series(1, 604) n",
	"INSERT INTO groups (id, name, created_by, created_at, updated_at, currency, time_zone) SELECT pg_temp.sid(2, n), CASE WHEN n = 0 THEN 'Home' ELSE 'Flat ' || n END, pg_temp.sid(1, CASE WHEN n = 0 THEN 1 ELSE 3 + 2 * n END), now() - interval '740 days', now(), 'EUR', 'Europe/Berlin' FROM generate_series(0, 300) n",
	"INSERT INTO group_memberships (group_id, user_id, role, joined_at) SELECT pg_temp.sid(2, 0), pg_temp.sid(1, u), CASE u WHEN 1 THEN 'admin' ELSE 'member' END, now() - interval '730 days' FROM generate_series(1, 4) u UNION ALL SELECT pg_temp.sid(2, n), pg_temp.sid(1, 3 + 2 * n + k), CASE k WHEN 0 THEN 'admin' ELSE 'member' END, now() - interval '700 days' FROM generate_series(1, 300) n, generate_series(0, 1) k UNION ALL SELECT pg_temp.sid(2, 2 * u - 1 + k), pg_temp.sid(1, u), 'member', now() - interval '400 days' FROM generate_series(1, 4) u, generate_series(0, 1) k",

	// Lists: H has 15 (13-15 archived), list 1 the shopping list; each small
	// household has one.
	"INSERT INTO lists (id, group_id, name, type, created_at, updated_at, archived_at) SELECT pg_temp.sid(3, n), pg_temp.sid(2, 0), CASE WHEN n = 1 THEN 'Groceries' ELSE 'List ' || n END, CASE WHEN n IN (1, 2, 3, 4, 5, 13) THEN 'shopping' ELSE 'todo' END, now() - make_interval(days => n * 40), now() - make_interval(hours => n), CASE WHEN n >= 13 THEN now() - make_interval(days => (n - 10) * 30) END FROM generate_series(1, 15) n UNION ALL SELECT pg_temp.sid(3, 1000 + n), pg_temp.sid(2, n), 'Shopping', 'shopping', now() - interval '600 days', now() - interval '1 day', NULL FROM generate_series(1, 300) n",

	// The household's grocery graph: 400 items with 800 aliases, 300 aisles,
	// 4,000 purchases and 2,000 bought-together pairs. No global rows: the
	// catalog ships in the app, and no migration adds any.
	"INSERT INTO canonical_items (id, group_id, name_de, name_en, category, default_unit, is_global, version, created_at, updated_at) SELECT pg_temp.sid(4, n), pg_temp.sid(2, 0), 'Ding ' || n, pg_temp.w(n) || ' ' || n, 'produce', '', false, n, now() - interval '700 days', now() - interval '700 days' FROM generate_series(1, 400) n",
	"INSERT INTO item_aliases (group_id, canonical_item_id, alias_text, lang, source, version) SELECT pg_temp.sid(2, 0), pg_temp.sid(4, n), pg_temp.w(n) || ' ' || n || ' ' || k, 'en', 'correction', 400 + 2 * (n - 1) + k FROM generate_series(1, 400) n, generate_series(1, 2) k",
	"INSERT INTO store_aisles (group_id, store_key, canonical_item_id, aisle, sort_order, version) SELECT pg_temp.sid(2, 0), 'default', pg_temp.sid(4, n), 'aisle ' || (n % 12), n, 1200 + n FROM generate_series(1, 300) n",
	"INSERT INTO purchase_history (group_id, canonical_item_id, quantity, version, purchased_at) SELECT pg_temp.sid(2, 0), pg_temp.sid(4, 1 + (i * 7) % 400), 1, 1500 + i, pg_temp.at(730, i, 4000) FROM generate_series(1, 4000) i UNION ALL SELECT pg_temp.sid(2, n), NULL, 1, i, pg_temp.at(600, i, 10) FROM generate_series(1, 300) n, generate_series(1, 10) i",
	"INSERT INTO item_cooccurrence (group_id, item_a_id, item_b_id, count, last_seen_at, version) SELECT pg_temp.sid(2, 0), pg_temp.sid(4, a), pg_temp.sid(4, a + b), 1 + (a + b) % 9, now() - make_interval(days => (a * b) % 700), 5500 + (a - 1) * 40 + b FROM generate_series(1, 50) a, generate_series(1, 40) b",
	"INSERT INTO grocery_versions (group_id, current_version) VALUES (pg_temp.sid(2, 0), 7500)",

	// Items: the shopping list has 300 on it (a quarter ticked) and 4,860
	// cleared over two years; lists 2-15 have 60 each, 20 of them deleted.
	"INSERT INTO list_items (list_id, name, quantity, unit, checked, position, created_at, updated_at, added_by, canonical_item_id, price_cents) SELECT pg_temp.sid(3, 1), pg_temp.w(n) || ' ' || n, 1 + n % 3, '', n % 4 = 0, n, now() - make_interval(days => n % 30), now() - make_interval(hours => n % 30), pg_temp.sid(1, 1 + n % 4), pg_temp.sid(4, 1 + n % 400), CASE WHEN n % 5 = 0 THEN 199 + n END FROM generate_series(0, 299) n",
	"INSERT INTO list_items (list_id, name, quantity, unit, checked, position, created_at, updated_at, deleted_at, added_by, canonical_item_id) SELECT pg_temp.sid(3, 1), pg_temp.w(i) || ' ' || (i % 97), 1, '', true, 300 + i, pg_temp.at(730, i, 4860), LEAST(now(), pg_temp.at(730, i, 4860) + interval '2 days'), LEAST(now(), pg_temp.at(730, i, 4860) + interval '2 days'), pg_temp.sid(1, 1 + i % 4), pg_temp.sid(4, 1 + i % 400) FROM generate_series(1, 4860) i",
	"INSERT INTO list_items (list_id, name, quantity, unit, checked, position, created_at, updated_at, deleted_at, added_by) SELECT pg_temp.sid(3, l), 'task ' || l || '-' || i, 1, '', i % 3 = 0, i, now() - make_interval(days => 700 - l * 40 + i), now() - make_interval(days => i), CASE WHEN i >= 40 THEN now() - make_interval(days => i) END, pg_temp.sid(1, 1 + i % 4) FROM generate_series(2, 15) l, generate_series(0, 59) i",
	"INSERT INTO list_items (list_id, name, quantity, unit, checked, position, created_at, updated_at, deleted_at, added_by) SELECT pg_temp.sid(3, 1000 + n), pg_temp.w(i) || ' ' || i, 1, '', i % 4 = 0, i, now() - make_interval(days => i * 20), now() - make_interval(days => i), CASE WHEN i >= 15 THEN now() - make_interval(days => i) END, pg_temp.sid(1, 3 + 2 * n) FROM generate_series(1, 300) n, generate_series(0, 19) i",

	// Recipes and two years of dinners (one most days, two weeks ahead).
	"INSERT INTO recipes (id, user_id, title, servings, group_id, visibility, created_at, updated_at) SELECT pg_temp.sid(6, n), pg_temp.sid(1, 1 + n % 4), 'Recipe ' || n, 4, pg_temp.sid(2, 0), 'household', now() - make_interval(days => 700 - n * 10), now() FROM generate_series(1, 60) n",
	"INSERT INTO meal_plans (group_id, date, slot, recipe_id, servings, cook_user_id, created_at, updated_at) SELECT pg_temp.sid(2, 0), (now() - make_interval(days => d))::date, 'dinner', pg_temp.sid(6, 1 + ((d + 100) * 13) % 60), 4, pg_temp.sid(1, 1 + (d + 100) % 4), now() - make_interval(days => d + 3), now() - make_interval(days => d + 3) FROM generate_series(-14, 730) d WHERE d % 5 <> 0",

	// Money: 800 expenses over two years split four ways, 24 settlements (the
	// last two pending), 5 recurring rules, 100 edits; 20 expenses per small
	// household split two ways.
	"INSERT INTO expenses (id, group_id, payer_id, amount, base_amount, description, category, currency, date, created_at, updated_at) SELECT pg_temp.sid(7, i), pg_temp.sid(2, 0), pg_temp.sid(1, 1 + i % 4), 500 + (i * 7919) % 14500, 500 + (i * 7919) % 14500, pg_temp.w(i) || ' run ' || i, (ARRAY['groceries','household','utilities','eating_out','other'])[1 + i % 5], 'EUR', pg_temp.at(730, i, 800), pg_temp.at(730, i, 800) + interval '1 hour', pg_temp.at(730, i, 800) + interval '1 hour' FROM generate_series(1, 800) i",
	"INSERT INTO splits (expense_id, user_id, amount, group_id, created_at) SELECT e.id, pg_temp.sid(1, k), e.amount / 4 + CASE WHEN k = 4 THEN e.amount % 4 ELSE 0 END, e.group_id, e.created_at FROM expenses e, generate_series(1, 4) k WHERE e.group_id = pg_temp.sid(2, 0)",
	"INSERT INTO expenses (id, group_id, payer_id, amount, base_amount, description, category, currency, date, created_at, updated_at) SELECT pg_temp.sid(7, 10000 + n * 20 + i), pg_temp.sid(2, n), pg_temp.sid(1, 3 + 2 * n + i % 2), 1000 + i * 37, 1000 + i * 37, 'shared ' || i, 'groceries', 'EUR', pg_temp.at(600, i, 20), pg_temp.at(600, i, 20), pg_temp.at(600, i, 20) FROM generate_series(1, 300) n, generate_series(0, 19) i",
	"INSERT INTO splits (expense_id, user_id, amount, group_id, created_at) SELECT e.id, m.user_id, e.amount / 2, e.group_id, e.created_at FROM expenses e JOIN group_memberships m ON m.group_id = e.group_id AND m.user_id IN (SELECT pg_temp.sid(1, 3 + 2 * x + k) FROM generate_series(1, 300) x, generate_series(0, 1) k) WHERE e.group_id <> pg_temp.sid(2, 0)",
	"INSERT INTO settlements (group_id, from_user_id, to_user_id, amount, created_at, status, created_by, responded_at) SELECT pg_temp.sid(2, 0), pg_temp.sid(1, 1 + m % 4), pg_temp.sid(1, 1 + (m + 1) % 4), 2000 + m * 150, pg_temp.at(720, m, 24), CASE WHEN m >= 23 THEN 'pending' ELSE 'confirmed' END, pg_temp.sid(1, 1 + m % 4), CASE WHEN m < 23 THEN pg_temp.at(720, m, 24) + interval '1 day' END FROM generate_series(1, 24) m",
	"INSERT INTO recurring_expenses (group_id, payer_id, amount, description, category, frequency, next_due, currency, anchor_day, created_at) SELECT pg_temp.sid(2, 0), pg_temp.sid(1, 1 + n % 4), 3000 * n, 'Rent part ' || n, 'utilities', 'monthly', now() + make_interval(days => n * 5), 'EUR', LEAST(28, n * 5), now() - interval '700 days' FROM generate_series(1, 5) n",
	"INSERT INTO expense_edits (expense_id, group_id, edited_by, edited_at, changed, amount_before, amount_after, currency_before, currency_after) SELECT pg_temp.sid(7, i * 8), pg_temp.sid(2, 0), pg_temp.sid(1, 1 + i % 4), pg_temp.at(730, i * 8, 800) + interval '2 hours', ARRAY['amount'], 1000, 1200, 'EUR', 'EUR' FROM generate_series(1, 100) i",

	// Chores: 25 with 100 turns each over two years (the last one pending);
	// three per small household with ten turns each.
	"INSERT INTO chores (id, group_id, name, rotation_type, frequency, assignment_type, assignment_config, start_date, created_at, updated_at) SELECT pg_temp.sid(5, c), pg_temp.sid(2, 0), 'Chore ' || c, 'schedule', CASE WHEN c % 5 = 0 THEN 'daily' ELSE 'weekly' END, 'round-robin', ARRAY[pg_temp.sid(1, 1), pg_temp.sid(1, 2), pg_temp.sid(1, 3), pg_temp.sid(1, 4)], now() - interval '730 days', now() - interval '730 days', now() FROM generate_series(1, 25) c UNION ALL SELECT pg_temp.sid(5, 1000 + n * 3 + c), pg_temp.sid(2, n), 'Chore ' || c, 'schedule', 'weekly', 'round-robin', ARRAY[pg_temp.sid(1, 3 + 2 * n), pg_temp.sid(1, 4 + 2 * n)], now() - interval '600 days', now() - interval '600 days', now() FROM generate_series(1, 300) n, generate_series(0, 2) c",
	"INSERT INTO chore_rotation_states (chore_id, member_order, current_index) SELECT id, assignment_config, 0 FROM chores WHERE group_id IN (SELECT id FROM groups WHERE name = 'Home' OR name LIKE 'Flat %')",
	"INSERT INTO chore_assignments (id, chore_id, user_id, status, due_date, assigned_at, completed_at) SELECT pg_temp.sid(8, c * 1000 + i), pg_temp.sid(5, c), pg_temp.sid(1, 1 + (c + i) % 4), CASE WHEN i = 100 THEN 'pending' WHEN i % 10 = 0 THEN 'skipped' ELSE 'completed' END, now() - make_interval(days => (100 - i) * 7) + make_interval(days => c % 7), now() - make_interval(days => (101 - i) * 7), CASE WHEN i < 100 THEN now() - make_interval(days => (100 - i) * 7) + make_interval(days => c % 7, hours => 3) END FROM generate_series(1, 25) c, generate_series(1, 100) i",
	"INSERT INTO chore_assignments (chore_id, user_id, status, due_date, assigned_at, completed_at) SELECT ch.id, ch.assignment_config[1 + i % 2], CASE WHEN i = 10 THEN 'pending' ELSE 'completed' END, now() - make_interval(days => (10 - i) * 7), now() - make_interval(days => (11 - i) * 7), CASE WHEN i < 10 THEN now() - make_interval(days => (10 - i) * 7, hours => -2) END FROM chores ch, generate_series(1, 10) i WHERE ch.group_id <> pg_temp.sid(2, 0)",
	"INSERT INTO chore_completions (assignment_id, completed_by, completed_at, group_id) SELECT a.id, a.user_id, a.completed_at, ch.group_id FROM chore_assignments a JOIN chores ch ON ch.id = a.chore_id WHERE a.status = 'completed'",

	// Pinwall, notifications and the activity log.
	"INSERT INTO pinwall_posts (group_id, user_id, content, created_at, remind_at, pos_x, pos_y, color, size) SELECT pg_temp.sid(2, 0), pg_temp.sid(1, 1 + i % 4), 'Note ' || i || ': ' || pg_temp.w(i), pg_temp.at(730, i, 400), CASE WHEN i % 13 = 0 THEN pg_temp.at(730, i, 400) + interval '3 days' END, (i * 37) % 1000, (i * 53) % 800, 'yellow', 'medium' FROM generate_series(1, 400) i UNION ALL SELECT pg_temp.sid(2, n), pg_temp.sid(1, 3 + 2 * n), 'Note ' || i, pg_temp.at(600, i, 5), NULL, i * 10, i * 10, 'yellow', 'medium' FROM generate_series(1, 300) n, generate_series(1, 5) i",
	"INSERT INTO notifications (user_id, type, title, body, data, is_read, read_at, created_at, group_id) SELECT pg_temp.sid(1, u), (ARRAY['list_activity','expense_created','chore_due','pinwall_post','settlement_requested'])[1 + i % 5], 'Update ' || i, 'Something happened in Home', jsonb_build_object('group_id', pg_temp.sid(2, 0)), i <= 735, CASE WHEN i <= 735 THEN pg_temp.at(730, i, 750) + interval '1 hour' END, pg_temp.at(730, i, 750), pg_temp.sid(2, 0) FROM generate_series(1, 4) u, generate_series(1, 750) i UNION ALL SELECT pg_temp.sid(1, u), 'list_activity', 'Update', 'Flat news', '{}'::jsonb, i < 4, NULL, pg_temp.at(600, i, 5), NULL FROM generate_series(5, 604) u, generate_series(1, 5) i",
	"INSERT INTO activity_logs (group_id, user_id, action, entity_type, entity_id, metadata, created_at) SELECT pg_temp.sid(2, 0), pg_temp.sid(1, 1 + i % 4), (ARRAY['created','updated','completed','deleted'])[1 + i % 4], (ARRAY['list_item','expense','chore','pinwall_post','list'])[1 + i % 5], gen_random_uuid(), jsonb_build_object('name', pg_temp.w(i)), pg_temp.at(730, i, 5000) FROM generate_series(1, 5000) i UNION ALL SELECT pg_temp.sid(2, n), pg_temp.sid(1, 3 + 2 * n), 'created', 'list_item', gen_random_uuid(), '{}'::jsonb, pg_temp.at(600, i, 10) FROM generate_series(1, 300) n, generate_series(1, 10) i",
}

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
		NewListOpsHandler(listHandler, testCfg.APIPrefix+"/v1", middleware.Idempotency(cnt.DB())).RegisterRoutes(r)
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
