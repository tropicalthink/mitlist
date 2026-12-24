// Package scaledata seeds households of the sizes the server is measured
// with: tests only, nothing in the server imports it.
package scaledata

import (
	"context"
	"fmt"
	"strconv"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// ID builds the fixed ids: kind 1 users, 2 households, 3
// lists, 4 canonical items, 5 chores, 6 recipes, 7 expenses, 8 chore turns.
func ID(kind, n int) uuid.UUID {
	return uuid.MustParse(fmt.Sprintf("5ca1e000-%04x-4000-8000-%012x", kind, n))
}

// Household seeds one household two years in (ID(2, 0): four people, 300 items on
// its shopping list, 800 expenses) among 300 small ones, as statements for one
// transaction.
var Household = []string{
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

// House is one big household: initial people on day 0, then joins and
// leaves every month for 24 months, and short-stay guests (ten days each, the
// last two still there). Person 1 runs it and never leaves; person 8 leaves
// in the first weeks and comes back on day 400.
type House struct {
	Key                    string
	N                      int // household ID(2, n)
	userBase               int // person p is ID(1, userBase+p)
	initial, joins, leaves int
	guests                 int
}

var Houses = []House{
	{Key: "co-living 40", N: 1001, userBase: 100000, initial: 40, joins: 5, leaves: 5, guests: 12},
	{Key: "hall 120", N: 1002, userBase: 200000, initial: 72, joins: 10, leaves: 8, guests: 24},
	{Key: "house 300", N: 1003, userBase: 300000, initial: 180, joins: 25, leaves: 20, guests: 24},
}

// Active is the number of people living there now: the regulars who stayed,
// the rejoiner and the two guests still there.
func (h House) Active() int {
	return h.initial + 24*h.joins - 24*h.leaves + 1 + 2
}

func (h House) Person(p int) uuid.UUID { return ID(1, h.userBase+p) }
func (h House) ID() uuid.UUID          { return ID(2, h.N) }

// SeedSQL is the house's two years, as statements run in one transaction.
// pres holds who lived there on each of the 731 days; every row's author is
// drawn from the people there that day. Per person living there now: 25
// expenses, 100 list items, 5 notes, 40 activity rows; a chore per four.
func (h House) SeedSQL() []string {
	m := h.Active()
	e := 25 * m
	r := strings.NewReplacer(
		"{H}", strconv.Itoa(h.N), "{UB}", strconv.Itoa(h.userBase), "{NAME}", h.Key,
		"{I}", strconv.Itoa(h.initial), "{J}", strconv.Itoa(h.joins), "{L}", strconv.Itoa(h.leaves),
		"{G}", strconv.Itoa(h.guests), "{E}", strconv.Itoa(e), "{S}", strconv.Itoa(e/8),
		"{C}", strconv.Itoa(m/4), "{LC}", strconv.Itoa(5+m/10), "{NI}", strconv.Itoa(100*m),
		"{P}", strconv.Itoa(5*m), "{A}", strconv.Itoa(40*m),
	)
	stmts := []string{
		"CREATE OR REPLACE FUNCTION pg_temp.sid(kind int, n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT ('5ca1e000-' || lpad(to_hex(kind), 4, '0') || '-4000-8000-' || lpad(to_hex(n), 12, '0'))::uuid $$",
		"CREATE OR REPLACE FUNCTION pg_temp.w(n int) RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT (ARRAY['milk','bread','eggs','butter','cheese','apples','bananas','tomatoes','onions','garlic','rice','pasta','coffee','tea','yogurt','chicken','salmon','spinach','carrots','potatoes','oats','honey','flour','sugar','salt','pepper','lemons','limes','cucumber','lettuce','tofu','beans','lentils','peas','corn','olive oil','vinegar','soap','paper towels','toothpaste'])[1 + (n % 40)] $$",
		"CREATE OR REPLACE FUNCTION pg_temp.day(float8) RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT now() - interval '730 days' + $1 * interval '1 day' $$",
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

// CrowdSize is how many ordinary households Crowd adds.
const CrowdSize = 3000

// Crowd is CrowdSize ordinary households (ID(2, 10000+n), people
// ID(1, 1000000+2n) and the next), so tables and indexes have the size of a
// service in use.
var Crowd = strings.Split(strings.NewReplacer("{F}", strconv.Itoa(CrowdSize)).Replace(`
INSERT INTO users (id, email, password_hash, first_name, last_name, is_active, is_verified, created_at, updated_at, time_zone, language) SELECT pg_temp.sid(1, 1000000 + n), 'crowd-' || n || '@example.com', 'x', 'Person' || n, 'Crowd', true, true, now() - interval '500 days', now(), 'Europe/Berlin', 'en' FROM generate_series(0, 2 * {F} - 1) n;
INSERT INTO groups (id, name, created_by, created_at, updated_at, currency, time_zone) SELECT pg_temp.sid(2, 10000 + n), 'Crowd ' || n, pg_temp.sid(1, 1000000 + 2 * n), now() - interval '500 days', now(), 'EUR', 'Europe/Berlin' FROM generate_series(0, {F} - 1) n;
INSERT INTO group_memberships (group_id, user_id, role, joined_at) SELECT pg_temp.sid(2, 10000 + n), pg_temp.sid(1, 1000000 + 2 * n + k), 'member', now() - interval '500 days' FROM generate_series(0, {F} - 1) n, generate_series(0, 1) k;
INSERT INTO lists (id, group_id, name, type, created_at, updated_at) SELECT pg_temp.sid(3, 10000000 + 3 * n + k), pg_temp.sid(2, 10000 + n), 'List ' || k, 'shopping', now() - interval '400 days', now() FROM generate_series(0, {F} - 1) n, generate_series(0, 2) k;
INSERT INTO list_items (list_id, name, quantity, unit, checked, position, created_at, updated_at, deleted_at, added_by) SELECT pg_temp.sid(3, 10000000 + 3 * n + i % 3), pg_temp.w(i) || ' ' || i, 1, '', i > 40, i, now() - make_interval(days => i), now() - make_interval(days => i), CASE WHEN i > 60 THEN now() - make_interval(days => i - 1) END, pg_temp.sid(1, 1000000 + 2 * n) FROM generate_series(0, {F} - 1) n, generate_series(1, 150) i;
INSERT INTO expenses (id, group_id, payer_id, amount, base_amount, description, category, currency, date, created_at, updated_at) SELECT pg_temp.sid(7, 200000000 + n * 50 + i), pg_temp.sid(2, 10000 + n), pg_temp.sid(1, 1000000 + 2 * n + i % 2), 1000 + i * 37, 1000 + i * 37, 'shared ' || i, 'groceries', 'EUR', now() - make_interval(days => i * 9), now() - make_interval(days => i * 9), now() FROM generate_series(0, {F} - 1) n, generate_series(0, 49) i;
INSERT INTO splits (expense_id, user_id, amount, group_id, created_at) SELECT pg_temp.sid(7, 200000000 + n * 50 + i), pg_temp.sid(1, 1000000 + 2 * n + k), (1000 + i * 37) / 2, pg_temp.sid(2, 10000 + n), now() - make_interval(days => i * 9) FROM generate_series(0, {F} - 1) n, generate_series(0, 49) i, generate_series(0, 1) k;
INSERT INTO chores (id, group_id, name, rotation_type, frequency, assignment_type, assignment_config, start_date, created_at, updated_at) SELECT pg_temp.sid(5, 10000000 + n * 4 + c), pg_temp.sid(2, 10000 + n), 'Chore ' || c, 'schedule', 'weekly', 'round-robin', ARRAY[pg_temp.sid(1, 1000000 + 2 * n), pg_temp.sid(1, 1000001 + 2 * n)], now() - interval '400 days', now() - interval '400 days', now() FROM generate_series(0, {F} - 1) n, generate_series(0, 3) c;
INSERT INTO chore_rotation_states (chore_id, member_order, current_index) SELECT pg_temp.sid(5, 10000000 + n), ARRAY[pg_temp.sid(1, 1000000 + 2 * (n / 4)), pg_temp.sid(1, 1000001 + 2 * (n / 4))], 0 FROM generate_series(0, 4 * {F} - 1) n;
INSERT INTO chore_assignments (chore_id, user_id, status, due_date, assigned_at, completed_at) SELECT pg_temp.sid(5, 10000000 + n), pg_temp.sid(1, 1000000 + 2 * (n / 4) + i % 2), CASE WHEN i = 20 THEN 'pending' ELSE 'completed' END, now() - make_interval(days => (20 - i) * 7), now() - make_interval(days => (21 - i) * 7), CASE WHEN i < 20 THEN now() - make_interval(days => (20 - i) * 7, hours => -2) END FROM generate_series(0, 4 * {F} - 1) n, generate_series(1, 20) i;
ANALYZE users, groups, group_memberships, lists, list_items, expenses, splits, chores, chore_assignments;
INSERT INTO chore_completions (assignment_id, completed_by, completed_at, group_id) SELECT a.id, a.user_id, a.completed_at, ch.group_id FROM chores ch JOIN chore_assignments a ON a.chore_id = ch.id AND a.status = 'completed' WHERE ch.id >= pg_temp.sid(5, 10000000);
INSERT INTO pinwall_posts (group_id, user_id, content, created_at, pos_x, pos_y, color, size) SELECT pg_temp.sid(2, 10000 + n), pg_temp.sid(1, 1000000 + 2 * n), 'Note ' || i, now() - make_interval(days => i * 20), i * 10, i * 10, 'yellow', 'medium' FROM generate_series(0, {F} - 1) n, generate_series(1, 8) i;
INSERT INTO notifications (user_id, type, title, body, data, is_read, created_at, group_id) SELECT pg_temp.sid(1, 1000000 + n), 'list_activity', 'Update', 'News', '{}'::jsonb, i > 3, now() - make_interval(days => i), pg_temp.sid(2, 10000 + n / 2) FROM generate_series(0, 2 * {F} - 1) n, generate_series(1, 30) i`), ";\n")

// Seed puts every household here into an empty, migrated database, once.
func Seed(ctx context.Context, conn *pgx.Conn) error {
	var seeded bool
	if err := conn.QueryRow(ctx, "SELECT EXISTS (SELECT 1 FROM groups WHERE id = $1)", ID(2, 0)).Scan(&seeded); err != nil || seeded {
		return err
	}
	stmts := append([]string{}, Household...)
	// Foreign keys and triggers are not run for each of the crowd's rows.
	stmts = append(stmts, "SET LOCAL session_replication_role = replica")
	stmts = append(stmts, Crowd...)
	stmts = append(stmts, "SET LOCAL session_replication_role = origin")
	for _, h := range Houses {
		stmts = append(stmts, h.SeedSQL()...)
		stmts = append(stmts, "DROP TABLE stay, pres, ex, part")
	}
	tx, err := conn.Begin(ctx)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback(ctx) }()
	for _, stmt := range stmts {
		if _, err := tx.Exec(ctx, stmt); err != nil {
			return fmt.Errorf("seed %.120s: %w", stmt, err)
		}
	}
	if err := tx.Commit(ctx); err != nil {
		return err
	}
	_, err = conn.Exec(ctx, "VACUUM ANALYZE")
	return err
}
