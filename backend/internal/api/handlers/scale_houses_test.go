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
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/container"
	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// The houses harness (plans/064, D-55) measures what grows with the number of
// people in a household: a 40-person co-living house, a 120-person student
// hall and a 300-person house, each two years in with people coming and
// going all the time.
//
//	MITLIST_SCALE=1 go test -run TestScaleHouses -count=1 -v ./internal/api/handlers/
//
// MITLIST_SCALE_N, MITLIST_SCALE_ONLY and MITLIST_SCALE_RESEED work as in
// TestScaleHarness; MITLIST_SCALE_HOUSES_OUT is the JSON report path.

// scaleHouse is one big household: initial people on day 0, then joins and
// leaves every month for 24 months, and short-stay guests (ten days each, the
// last two still there). Person 1 runs it and never leaves; person 8 leaves
// in the first weeks and comes back on day 400.
type scaleHouse struct {
	key                    string
	n                      int // household scaleID(2, n)
	userBase               int // person p is scaleID(1, userBase+p)
	initial, joins, leaves int
	guests                 int
}

var scaleHouses = []scaleHouse{
	{key: "co-living 40", n: 1001, userBase: 100000, initial: 40, joins: 5, leaves: 5, guests: 12},
	{key: "hall 120", n: 1002, userBase: 200000, initial: 72, joins: 10, leaves: 8, guests: 24},
	{key: "house 300", n: 1003, userBase: 300000, initial: 180, joins: 25, leaves: 20, guests: 24},
}

// active is the number of people living there now: the regulars who stayed,
// the rejoiner and the two guests still there.
func (h scaleHouse) active() int {
	return h.initial + 24*h.joins - 24*h.leaves + 1 + 2
}

func (h scaleHouse) person(p int) uuid.UUID { return scaleID(1, h.userBase+p) }
func (h scaleHouse) id() uuid.UUID          { return scaleID(2, h.n) }

// seedSQL is the house's two years, as statements run in one transaction.
// pres holds who lived there on each of the 731 days; every row's author is
// drawn from the people there that day. Per person living there now: 25
// expenses, 100 list items, 5 notes, 40 activity rows; a chore per four.
func (h scaleHouse) seedSQL() []string {
	m := h.active()
	e := 25 * m
	r := strings.NewReplacer(
		"{H}", strconv.Itoa(h.n), "{UB}", strconv.Itoa(h.userBase), "{NAME}", h.key,
		"{I}", strconv.Itoa(h.initial), "{J}", strconv.Itoa(h.joins), "{L}", strconv.Itoa(h.leaves),
		"{G}", strconv.Itoa(h.guests), "{E}", strconv.Itoa(e), "{S}", strconv.Itoa(e/8),
		"{C}", strconv.Itoa(m/4), "{LC}", strconv.Itoa(5+m/10), "{NI}", strconv.Itoa(100*m),
		"{P}", strconv.Itoa(5*m), "{A}", strconv.Itoa(40*m),
	)
	stmts := []string{
		"CREATE TEMP TABLE stay (p int, uid uuid, joined timestamptz, left_at timestamptz, guest bool) ON COMMIT DROP",
		"INSERT INTO stay SELECT p, pg_temp.sid(1, {UB} + p), pg_temp.day(CASE WHEN p <= {I} THEN 0 ELSE (p - {I}) * 730.0 / (24 * {J}) END), CASE WHEN p BETWEEN 4 AND 3 + 24 * {L} THEN pg_temp.day((p - 3.5) * 730.0 / (24 * {L})) END, false FROM generate_series(1, {I} + 24 * {J}) p",
		"INSERT INTO stay SELECT 8, pg_temp.sid(1, {UB} + 8), pg_temp.day(400), NULL, false",
		"INSERT INTO stay SELECT 90000 + g, pg_temp.sid(1, {UB} + 90000 + g), pg_temp.day(g * 700.0 / {G}), CASE WHEN g <= {G} - 2 THEN pg_temp.day(g * 700.0 / {G} + 10) END, true FROM generate_series(1, {G}) g",
		"CREATE TEMP TABLE pres ON COMMIT DROP AS SELECT d, array_agg(s.uid ORDER BY s.uid) AS us FROM generate_series(0, 730) d JOIN stay s ON s.joined <= pg_temp.day(d) AND (s.left_at IS NULL OR s.left_at > pg_temp.day(d)) GROUP BY d",
		"CREATE OR REPLACE FUNCTION pg_temp.who(int, bigint) RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT us[1 + ($2 % cardinality(us))] FROM pres WHERE pres.d = LEAST(730, GREATEST(0, $1)) $$",

		"INSERT INTO users (id, email, password_hash, first_name, last_name, is_active, is_verified, is_guest, guest_last_seen_at, created_at, updated_at, time_zone, language) SELECT DISTINCT ON (uid) uid, 'house{H}-' || p || '@example.com', 'x', CASE WHEN guest THEN 'Guest' ELSE 'Resident' END || p, 'House', true, true, guest, CASE WHEN guest THEN now() END, joined - interval '1 day', now(), 'Europe/Berlin', 'en' FROM stay ORDER BY uid, joined",
		"INSERT INTO groups (id, name, created_by, created_at, updated_at, currency, time_zone) VALUES (pg_temp.sid(2, {H}), '{NAME}', pg_temp.sid(1, {UB} + 1), pg_temp.day(-1), now(), 'EUR', 'Europe/Berlin')",
		"INSERT INTO group_memberships (group_id, user_id, role, joined_at, left_at) SELECT DISTINCT ON (uid) pg_temp.sid(2, {H}), uid, CASE WHEN p <= 3 THEN 'admin' ELSE 'member' END, joined, left_at FROM stay ORDER BY uid, joined DESC",
		"INSERT INTO group_invites (group_id, code, expires_at, created_by) SELECT pg_temp.sid(2, {H}), 'H{H}P' || p || 'T' || extract(epoch FROM joined)::bigint, joined + interval '7 days', pg_temp.sid(1, {UB} + 1) FROM stay WHERE joined > pg_temp.day(0)",
		"INSERT INTO group_invites (group_id, code, expires_at, created_by) VALUES (pg_temp.sid(2, {H}), 'HOUSE{H}', now() + interval '7 days', pg_temp.sid(1, {UB} + 1))",

		// Money: most expenses shared by 2-6 of the people there that day, one
		// in sixty by everyone (bills); an eighth as many settlements, the last
		// ten pending.
		"CREATE TEMP TABLE ex ON COMMIT DROP AS SELECT i, pg_temp.sid(7, {H} * 100000 + i) AS id, pg_temp.day(i * 730.0 / {E}) AS at, floor(i * 730.0 / {E})::int AS d, (500 + (i * 7919) % 14500)::bigint AS amount, i % 60 = 0 AS everyone FROM generate_series(1, {E}) i",
		"CREATE TEMP TABLE part ON COMMIT DROP AS SELECT ex.i, j, pr.us[1 + ((ex.i * 7919 + j) % cardinality(pr.us))] AS uid, CASE WHEN ex.everyone THEN cardinality(pr.us) ELSE LEAST(cardinality(pr.us), 2 + ex.i % 5) END AS k FROM ex JOIN pres pr ON pr.d = ex.d CROSS JOIN LATERAL generate_series(0, CASE WHEN ex.everyone THEN cardinality(pr.us) ELSE LEAST(cardinality(pr.us), 2 + ex.i % 5) END - 1) j",
		"INSERT INTO expenses (id, group_id, payer_id, amount, base_amount, description, category, currency, date, created_at, updated_at) SELECT ex.id, pg_temp.sid(2, {H}), p.uid, ex.amount, ex.amount, CASE WHEN ex.everyone THEN 'Bills ' ELSE pg_temp.w(ex.i) || ' ' END || ex.i, (ARRAY['groceries','household','utilities','eating_out','other'])[1 + ex.i % 5], 'EUR', ex.at, ex.at, ex.at FROM ex JOIN part p ON p.i = ex.i AND p.j = 0",
		"INSERT INTO splits (expense_id, user_id, amount, is_settled, group_id, created_at) SELECT ex.id, p.uid, ex.amount / p.k + CASE WHEN p.j = 0 THEN ex.amount % p.k ELSE 0 END, p.j = 0, pg_temp.sid(2, {H}), ex.at FROM ex JOIN part p ON p.i = ex.i",
		"INSERT INTO settlements (group_id, from_user_id, to_user_id, amount, created_at, status, created_by, responded_at) SELECT pg_temp.sid(2, {H}), a, b, 1000 + (i * 37) % 5000, at, CASE WHEN i > {S} - 10 THEN 'pending' ELSE 'confirmed' END, a, CASE WHEN i <= {S} - 10 THEN at + interval '1 day' END FROM (SELECT i, pg_temp.day(i * 730.0 / {S}) AS at, pg_temp.who(floor(i * 730.0 / {S})::int, i * 7919) AS a, pg_temp.who(floor(i * 730.0 / {S})::int, i * 7919 + 1) AS b FROM generate_series(1, {S}) i) t WHERE a <> b",
		"INSERT INTO recurring_expenses (group_id, payer_id, amount, description, category, frequency, next_due, currency, anchor_day, created_at) SELECT pg_temp.sid(2, {H}), pg_temp.sid(1, {UB} + 1), 50000 * n, 'House bill ' || n, 'utilities', 'monthly', now() + make_interval(days => n * 5), 'EUR', LEAST(28, n * 5), pg_temp.day(0) FROM generate_series(1, 3) n",

		// Chores: each rotates through eight of today's people, weekly for two
		// years, turns done by whoever lived there then; the last turn pending.
		"INSERT INTO chores (id, group_id, name, rotation_type, frequency, assignment_type, assignment_config, start_date, created_at, updated_at) SELECT pg_temp.sid(5, {H} * 1000 + c), pg_temp.sid(2, {H}), 'Chore ' || c, 'schedule', 'weekly', 'round-robin', ARRAY(SELECT pg_temp.who(730, c * 13 + k) FROM generate_series(0, 7) k), pg_temp.day(0), pg_temp.day(0), now() FROM generate_series(1, {C}) c",
		"INSERT INTO chore_rotation_states (chore_id, member_order, current_index) SELECT id, assignment_config, 1 FROM chores WHERE group_id = pg_temp.sid(2, {H})",
		"INSERT INTO chore_assignments (chore_id, user_id, status, due_date, assigned_at, completed_at) SELECT pg_temp.sid(5, {H} * 1000 + c), CASE WHEN i = 104 THEN pg_temp.who(730, c * 13) ELSE pg_temp.who(730 - (104 - i) * 7, c * 31 + i) END, CASE WHEN i = 104 THEN 'pending' WHEN i % 10 = 0 THEN 'skipped' ELSE 'completed' END, now() - make_interval(days => (104 - i) * 7) + make_interval(days => c % 7), now() - make_interval(days => (105 - i) * 7), CASE WHEN i < 104 AND i % 10 <> 0 THEN now() - make_interval(days => (104 - i) * 7) + make_interval(days => c % 7, hours => 3) END FROM generate_series(1, {C}) c, generate_series(1, 104) i",
		"INSERT INTO chore_completions (assignment_id, completed_by, completed_at, group_id) SELECT a.id, a.user_id, a.completed_at, ch.group_id FROM chore_assignments a JOIN chores ch ON ch.id = a.chore_id WHERE ch.group_id = pg_temp.sid(2, {H}) AND a.status = 'completed'",

		// Lists: the last week's items are open (one in seven claimed), older
		// ones ticked and cleared.
		"INSERT INTO lists (id, group_id, name, type, created_at, updated_at) SELECT pg_temp.sid(3, {H} * 1000 + l), pg_temp.sid(2, {H}), CASE WHEN l = 1 THEN 'House shop' ELSE 'List ' || l END, CASE WHEN l <= 3 THEN 'shopping' ELSE 'todo' END, pg_temp.day(l), now() FROM generate_series(1, {LC}) l",
		"INSERT INTO list_items (list_id, name, quantity, unit, checked, position, created_at, updated_at, deleted_at, added_by, claimed_by, claimed_at) SELECT pg_temp.sid(3, {H} * 1000 + 1 + i % {LC}), pg_temp.w(i) || ' ' || i, 1, '', at < now() - interval '7 days', i, at, at, CASE WHEN at < now() - interval '7 days' THEN at + interval '2 days' END, pg_temp.who(d, i * 7919), CASE WHEN at >= now() - interval '7 days' AND i % 7 = 0 THEN pg_temp.who(d, i * 7919 + 3) END, CASE WHEN at >= now() - interval '7 days' AND i % 7 = 0 THEN at END FROM (SELECT i, pg_temp.day(i * 730.0 / {NI}) AS at, floor(i * 730.0 / {NI})::int AS d FROM generate_series(1, {NI}) i) t",

		// Meals (a third of days), the pinwall, the activity log and inboxes.
		"INSERT INTO recipes (id, user_id, title, servings, group_id, visibility, created_at, updated_at) SELECT pg_temp.sid(6, {H} * 100 + n), pg_temp.who(n * 20, n), 'House recipe ' || n, 8, pg_temp.sid(2, {H}), 'household', pg_temp.day(n * 20), now() FROM generate_series(1, 30) n",
		"INSERT INTO meal_plans (group_id, date, slot, recipe_id, servings, cook_user_id, created_at, updated_at) SELECT pg_temp.sid(2, {H}), (now() - make_interval(days => d))::date, 'dinner', pg_temp.sid(6, {H} * 100 + 1 + (d + 100) % 30), 8, pg_temp.who(730 - d, d + 100), now() - make_interval(days => d + 3), now() - make_interval(days => d + 3) FROM generate_series(-14, 730) d WHERE d % 3 = 0",
		"INSERT INTO pinwall_posts (group_id, user_id, content, created_at, remind_at, pos_x, pos_y, color, size) SELECT pg_temp.sid(2, {H}), pg_temp.who(floor(i * 730.0 / {P})::int, i), 'Note ' || i || ': ' || pg_temp.w(i), pg_temp.day(i * 730.0 / {P}), CASE WHEN i % 13 = 0 THEN pg_temp.day(i * 730.0 / {P}) + interval '3 days' END, (i * 37) % 2000, (i * 53) % 1600, 'yellow', 'medium' FROM generate_series(1, {P}) i",
		"INSERT INTO activity_logs (group_id, user_id, action, entity_type, entity_id, metadata, created_at) SELECT pg_temp.sid(2, {H}), pg_temp.who(floor(i * 730.0 / {A})::int, i), (ARRAY['created','updated','completed','deleted'])[1 + i % 4], (ARRAY['list_item','expense','chore','pinwall_post','list'])[1 + i % 5], gen_random_uuid(), jsonb_build_object('name', pg_temp.w(i)), pg_temp.day(i * 730.0 / {A}) FROM generate_series(1, {A}) i",
		"INSERT INTO notifications (user_id, type, title, body, data, is_read, read_at, created_at, group_id) SELECT s.uid, (ARRAY['list_items_added','expense_created','chore_due','pinwall_reminder','settlement_requested'])[1 + i % 5], 'Update ' || i, 'Something happened in {NAME}', jsonb_build_object('group_id', pg_temp.sid(2, {H})), i > 10, CASE WHEN i > 10 THEN now() - make_interval(hours => i) END, now() - make_interval(hours => i), pg_temp.sid(2, {H}) FROM stay s, generate_series(1, 200) i WHERE s.left_at IS NULL",
	}
	for i, s := range stmts {
		stmts[i] = r.Replace(s)
	}
	return stmts
}

// seedScaleHouses seeds the big households beside the harness's own unless
// they are already there.
func seedScaleHouses(t *testing.T) {
	ctx := context.Background()
	conn, err := testDB.Acquire(ctx)
	require.NoError(t, err)
	defer conn.Release()
	for _, h := range scaleHouses {
		var seeded bool
		require.NoError(t, conn.QueryRow(ctx, "SELECT EXISTS (SELECT 1 FROM groups WHERE id = $1)", h.id()).Scan(&seeded))
		if seeded && os.Getenv("MITLIST_SCALE_RESEED") != "1" {
			continue
		}
		if seeded {
			_, err := conn.Exec(ctx, "DELETE FROM groups WHERE id = $1", h.id())
			require.NoError(t, err)
			_, err = conn.Exec(ctx, "DELETE FROM users WHERE email LIKE $1", fmt.Sprintf("house%d-%%", h.n))
			require.NoError(t, err)
		}
		tx, err := conn.Begin(ctx)
		require.NoError(t, err)
		start := time.Now()
		for _, stmt := range append([]string{
			"CREATE OR REPLACE FUNCTION pg_temp.sid(kind int, n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT ('5ca1e000-' || lpad(to_hex(kind), 4, '0') || '-4000-8000-' || lpad(to_hex(n), 12, '0'))::uuid $$",
			"CREATE OR REPLACE FUNCTION pg_temp.w(n int) RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT (ARRAY['milk','bread','eggs','butter','cheese','apples','bananas','tomatoes','onions','garlic','rice','pasta','coffee','tea','yogurt','chicken','salmon','spinach','carrots','potatoes','oats','honey','flour','sugar','salt','pepper','lemons','limes','cucumber','lettuce','tofu','beans','lentils','peas','corn','olive oil','vinegar','soap','paper towels','toothpaste'])[1 + (n % 40)] $$",
			"CREATE OR REPLACE FUNCTION pg_temp.day(float8) RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT now() - interval '730 days' + $1 * interval '1 day' $$",
		}, h.seedSQL()...) {
			if _, err := tx.Exec(ctx, stmt); err != nil {
				_ = tx.Rollback(ctx)
				require.NoError(t, err, "seed %s: %.160s", h.key, stmt)
			}
		}
		require.NoError(t, tx.Commit(ctx))
		t.Logf("scale: seeded %s in %s", h.key, time.Since(start).Round(time.Millisecond))
	}
	_, err = conn.Exec(ctx, "ANALYZE")
	require.NoError(t, err)
}

// houseEndpoints are the requests that list or fan out to a household's
// people, sent as the app sends them, by the person who runs the house.
func houseEndpoints(h scaleHouse, now time.Time, everyone []uuid.UUID) []scaleEndpoint {
	gid := h.id().String()
	loc, _ := time.LoadLocation("Europe/Berlin")
	local := now.In(loc)
	monthStart := time.Date(local.Year(), local.Month(), 1, 0, 0, 0, 0, loc)
	cal := url.Values{"group_id": {gid}, "from": {monthStart.Format(time.RFC3339)}, "to": {monthStart.AddDate(0, 1, 0).Format(time.RFC3339)}, "include": {"external"}}
	p := h.key + " "
	return []scaleEndpoint{
		{name: p + "GET /groups/{id}/members", method: "GET", path: "/groups/" + gid + "/members?include_former=true"},
		{name: p + "GET /groups/{id}", method: "GET", path: "/groups/" + gid},
		{name: p + "GET /groups/{id}/home", method: "GET", path: "/groups/" + gid + "/home?date=" + local.Format("2006-01-02")},
		{name: p + "GET /activity", method: "GET", path: "/activity?group_id=" + gid + "&limit=50"},
		{name: p + "GET /finance/summary", method: "GET", path: "/finance/summary?group_id=" + gid},
		{name: p + "GET /finance/settlements", method: "GET", path: "/finance/settlements?group_id=" + gid + "&limit=50&offset=0"},
		{name: p + "GET /expenses", method: "GET", path: "/expenses?group_id=" + gid + "&limit=50&offset=0"},
		{name: p + "POST /expenses everyone", method: "POST", path: "/expenses", body: func(int) any { return houseExpense(h, everyone, 120000) }},
		{name: p + "GET /chores/current", method: "GET", path: "/chores/current?group_id=" + gid + "&limit=100&offset=0&due_soon_days=7"},
		{name: p + "GET /chores", method: "GET", path: "/chores?group_id=" + gid + "&limit=50&offset=0"},
		{name: p + "GET /chores/load", method: "GET", path: "/chores/load?group_id=" + gid + "&days=30"},
		{name: p + "GET /calendar month", method: "GET", path: "/calendar?" + cal.Encode()},
		{name: p + "GET /widget/snapshot", method: "GET", path: "/widget/snapshot"},
		{name: p + "GET /groups/{id}/weekly-summary", method: "GET", path: "/groups/" + gid + "/weekly-summary?tz=Europe%2FBerlin"},
		{name: p + "POST /groups/{id}/members invite", method: "POST", path: "/groups/" + gid + "/members", body: func(int) any { return map[string]any{} }},
		{name: p + "GET /groups/invites/{code}", method: "GET", path: "/groups/invites/HOUSE" + strconv.Itoa(h.n)},
		{name: p + "GET /lists", method: "GET", path: "/lists?group_id=" + gid + "&limit=50&offset=0"},
		{name: p + "GET /notifications", method: "GET", path: "/notifications?limit=50&offset=0"},
	}
}

// houseExpense is an expense the house's first person paid, split equally
// between the people given, as the app sends it.
func houseExpense(h scaleHouse, between []uuid.UUID, amount int64) map[string]any {
	splits := make([]map[string]any, len(between))
	for i, id := range between {
		splits[i] = map[string]any{"user_id": id}
	}
	return map[string]any{
		"group_id": h.id(), "payer_id": h.person(1), "amount": amount, "description": "harness split",
		"category": "utilities", "currency": "EUR", "date": time.Now().UTC().Format(time.RFC3339), "split_mode": "equal", "splits": splits,
	}
}

func TestScaleHouses(t *testing.T) {
	if os.Getenv("MITLIST_SCALE") != "1" {
		t.Skip("set MITLIST_SCALE=1 to run the scale harness")
	}
	if testDB == nil {
		t.Skip("test database not connected")
	}
	seedScaleData(t)
	seedScaleHouses(t)
	ctx := context.Background()
	n := 21
	if v, err := strconv.Atoi(os.Getenv("MITLIST_SCALE_N")); err == nil && v > 0 {
		n = v
	}
	tr := &scaleTracer{}
	router, cnt := scaleRouter(t, tr)

	var endpoints []scaleEndpoint
	tokens := map[string]string{}
	for _, h := range scaleHouses {
		_, err := testDB.Exec(ctx, "DELETE FROM expenses WHERE group_id = $1 AND description = 'harness split'", h.id())
		require.NoError(t, err)
		_, err = testDB.Exec(ctx, "DELETE FROM group_invites WHERE group_id = $1 AND code NOT LIKE 'H%'", h.id())
		require.NoError(t, err)
		everyone := houseMembers(t, h)
		t.Logf("scale: %s: %d people living there, %d who left", h.key, len(everyone), houseFormerCount(t, h))
		access, _, err := cnt.JWT().GenerateTokenPair(h.person(1).String(), nil)
		require.NoError(t, err)
		tokens[h.key] = access
		for _, ep := range houseEndpoints(h, time.Now(), everyone) {
			tokens[ep.name] = access
			endpoints = append(endpoints, ep)
		}
	}
	results := runScale(t, router, tr, filterScale(endpoints), n, func(ep scaleEndpoint, round int) *http.Request {
		var body any
		if ep.body != nil {
			body = ep.body(round)
		}
		return buildRequest(t, ep.method, "/api/v1"+ep.path, body, tokens[ep.name])
	})
	reportScale(t, results, n, os.Getenv("MITLIST_SCALE_HOUSES_OUT"))

	if os.Getenv("MITLIST_SCALE_ONLY") == "" {
		for _, h := range scaleHouses {
			reportHouseFanOut(t, router, cnt, h, tokens[h.key])
		}
	}
}

// houseMembers lists the people living in the house now.
func houseMembers(t *testing.T, h scaleHouse) []uuid.UUID {
	rows, err := testDB.Query(context.Background(), "SELECT user_id FROM group_memberships WHERE group_id = $1 AND left_at IS NULL ORDER BY user_id", h.id())
	require.NoError(t, err)
	defer rows.Close()
	var ids []uuid.UUID
	for rows.Next() {
		var id uuid.UUID
		require.NoError(t, rows.Scan(&id))
		ids = append(ids, id)
	}
	require.NoError(t, rows.Err())
	return ids
}

func houseFormerCount(t *testing.T, h scaleHouse) int {
	var n int
	require.NoError(t, testDB.QueryRow(context.Background(), "SELECT count(*) FROM group_memberships WHERE group_id = $1 AND left_at IS NOT NULL", h.id()).Scan(&n))
	return n
}

// reportHouseFanOut sends one of each household write with every person's
// stream open (the worst case: everyone has the app in front of them), runs
// the notification digests, and logs what each write reached: SSE frames and
// bytes delivered to the household's streams, and inbox rows (one per
// notified person, each also a push when their preferences allow). Then the
// notifications a person gets in a week at the rate of the house's last
// seven days.
func reportHouseFanOut(t *testing.T, router http.Handler, cnt *container.Container, h scaleHouse, token string) {
	ctx := context.Background()
	gid := h.id()
	hub := cnt.SSEHub()
	everyone := houseMembers(t, h)
	// MITLIST_SCALE_PRESENCE=delta opens every stream as the app does since
	// it asks for presence deltas; unset, as older apps do.
	opts := sse.SubscribeOptions{PresenceDelta: os.Getenv("MITLIST_SCALE_PRESENCE") == "delta"}
	chans := make([]chan []byte, len(everyone))
	for i, id := range everyone {
		chans[i] = hub.SubscribeWith(gid.String(), id.String(), opts)
	}
	defer func() {
		for _, ch := range chans {
			hub.Unsubscribe(gid.String(), ch)
		}
	}()
	drain := func() (frames, bytes int) {
		time.Sleep(50 * time.Millisecond)
		for _, ch := range chans {
			for empty := false; !empty; {
				select {
				case b := <-ch:
					frames++
					bytes += len(b)
				default:
					empty = true
				}
			}
		}
		return frames, bytes
	}
	digests := []interface{ RunAt(time.Time) }{
		jobs.NewActivityNotificationDigest(testDB, cnt.NotificationService(), logger.New("test")),
		jobs.NewListNotificationDigest(testDB, cnt.NotificationService(), logger.New("test")),
	}
	notified := func(since time.Time) int {
		for _, table := range []string{"activity_notification_batches", "list_notification_batches"} {
			_, err := testDB.Exec(ctx, "UPDATE "+table+" SET deliver_after = now() - interval '1 second' WHERE group_id = $1", gid)
			require.NoError(t, err)
		}
		for _, d := range digests {
			d.RunAt(noonTomorrow()) // not in the household's quiet night hours
		}
		var n int
		require.NoError(t, testDB.QueryRow(ctx, "SELECT count(*) FROM notifications WHERE group_id = $1 AND created_at >= $2", gid, since).Scan(&n))
		return n
	}
	send := func(method, path string, body any) {
		rec := httptest.NewRecorder()
		router.ServeHTTP(rec, buildRequest(t, method, "/api/v1"+path, body, token))
		require.Truef(t, rec.Code >= 200 && rec.Code < 300, "%s %s: %d %s", method, path, rec.Code, rec.Body.String())
	}
	var others []uuid.UUID
	for _, id := range everyone {
		if id != h.person(1) {
			others = append(others, id)
		}
	}
	list := scaleID(3, h.n*1000+1).String()
	var chore string
	require.NoError(t, testDB.QueryRow(ctx, "SELECT c.id::text FROM chores c JOIN chore_assignments a ON a.chore_id = c.id AND a.status = 'pending' WHERE c.group_id = $1 ORDER BY c.id LIMIT 1", gid).Scan(&chore))

	actions := []struct {
		name string
		do   func()
	}{
		{"expense, 3 people", func() {
			send("POST", "/expenses", houseExpense(h, []uuid.UUID{h.person(1), others[0], others[1]}, 3000))
		}},
		{"expense, everyone", func() { send("POST", "/expenses", houseExpense(h, everyone, 120000)) }},
		{"4 list items, one visit", func() {
			for i := 0; i < 4; i++ {
				send("POST", "/lists/"+list+"/items", map[string]any{"name": fmt.Sprintf("fanout %d", i), "quantity": 1})
			}
		}},
		{"chore done", func() { send("POST", "/chores/"+chore+"/complete", map[string]any{}) }},
		{"pinwall note", func() {
			send("POST", "/pinwall/posts", map[string]any{"group_id": gid, "content": "Fan-out note"})
		}},
		{"settlement", func() {
			send("POST", "/finance/settlements", map[string]any{"group_id": gid, "from_user_id": h.person(1), "to_user_id": others[0], "amount": 500})
		}},
		{"presence (one app closes)", func() {
			hub.Unsubscribe(gid.String(), chans[0])
			chans[0] = make(chan []byte)
			hub.BroadcastPresence(gid.String())
		}},
		{"presence (one app opens)", func() {
			chans[0] = hub.SubscribeWith(gid.String(), everyone[0].String(), opts)
			hub.BroadcastPresence(gid.String())
		}},
	}
	var b strings.Builder
	fmt.Fprintf(&b, "\n%s, %d streams open: what one write reaches\n%-28s %8s %10s %9s\n", h.key, len(chans), "action", "frames", "sse-bytes", "notified")
	notified(time.Now())                // send what the measured requests left queued, so each action is counted alone
	hub.BroadcastPresence(gid.String()) // what the handler does on every connect
	drain()
	for _, a := range actions {
		since := time.Now()
		a.do()
		frames, bytes := drain()
		fmt.Fprintf(&b, "%-28s %8d %10d %9d\n", a.name, frames, bytes, notified(since))
		drain()
	}
	b.WriteString(houseWeeklyNotifications(t, h, len(everyone)))
	t.Log(b.String())

	_, err := testDB.Exec(ctx, "DELETE FROM expenses WHERE group_id = $1 AND description = 'harness split'", gid)
	require.NoError(t, err)
	_, err = testDB.Exec(ctx, "DELETE FROM list_items WHERE list_id = $1 AND name LIKE 'fanout %'", scaleID(3, h.n*1000+1))
	require.NoError(t, err)
}

// houseWeeklyNotifications counts what the house's last seven days send each
// person under the dispatch rules: every expense and every list-adding visit
// (four items a visit) notifies everyone but its author, a chore turn reminds
// its holder twice (the day before and the day), a pinwall reminder and the
// weekly digest reach everyone, a settlement its counterparty. It counts
// expenses both ways: to everyone (today) and to the people in each one.
func houseWeeklyNotifications(t *testing.T, h scaleHouse, people int) string {
	ctx := context.Background()
	var expenses, expenseParticipants, items, turns, reminders, settlements int
	require.NoError(t, testDB.QueryRow(ctx, `
		SELECT (SELECT count(*) FROM expenses WHERE group_id = $1 AND date >= now() - interval '7 days' AND description <> 'harness split'),
		       (SELECT count(*) FROM splits s JOIN expenses e ON e.id = s.expense_id WHERE e.group_id = $1 AND e.date >= now() - interval '7 days' AND e.description <> 'harness split' AND s.user_id <> e.payer_id),
		       (SELECT count(*) FROM list_items li JOIN lists l ON l.id = li.list_id WHERE l.group_id = $1 AND li.created_at >= now() - interval '7 days' AND li.name NOT LIKE 'fanout %'),
		       (SELECT count(*) FROM chore_assignments a JOIN chores c ON c.id = a.chore_id WHERE c.group_id = $1 AND a.due_date >= now() - interval '7 days' AND a.due_date < now()),
		       (SELECT count(*) FROM pinwall_posts WHERE group_id = $1 AND remind_at >= now() - interval '7 days' AND remind_at < now()),
		       (SELECT count(*) FROM settlements WHERE group_id = $1 AND created_at >= now() - interval '7 days')`, h.id()).
		Scan(&expenses, &expenseParticipants, &items, &turns, &reminders, &settlements))
	visits := (items + 3) / 4
	others := float64(people-1) / float64(people)
	perPerson := map[string]float64{
		"expenses, to everyone":     float64(expenses) * others,
		"expenses, to participants": float64(expenseParticipants) / float64(people),
		"list visits":               float64(visits) * others,
		"chore reminders":           2 * float64(turns) / float64(people),
		"pinwall reminders":         float64(reminders),
		"settlement requests":       float64(settlements) / float64(people),
		"weekly digest":             1,
	}
	keys := make([]string, 0, len(perPerson))
	for k := range perPerson {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	var b strings.Builder
	fmt.Fprintf(&b, "%s, last 7 days: %d expenses, %d list items (%d visits), %d chore turns, %d pinwall reminders, %d settlements\nnotifications per person per week:\n", h.key, expenses, items, visits, turns, reminders, settlements)
	var toEveryone, toParticipants float64
	for _, k := range keys {
		fmt.Fprintf(&b, "  %-28s %6.1f\n", k, perPerson[k])
		if k != "expenses, to participants" {
			toEveryone += perPerson[k]
		}
		if k != "expenses, to everyone" {
			toParticipants += perPerson[k]
		}
	}
	fmt.Fprintf(&b, "  total with expenses to everyone %.1f, to participants %.1f\n", toEveryone, toParticipants)
	raw, _ := json.Marshal(perPerson)
	t.Logf("scale: weekly %s %s", h.key, raw)
	return b.String()
}
