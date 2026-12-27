package handlers

import (
	"context"
	"fmt"
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// userLink is a column that points at users(id).
type userLink struct{ table, column string }

func (l userLink) String() string { return l.table + "." + l.column }

// userLinks lists every column in the schema with a foreign key to users, so
// a table added later is covered without touching this test.
func userLinks(t *testing.T) []userLink {
	t.Helper()
	rows, err := testDB.Query(context.Background(), `
		SELECT DISTINCT cl.relname, a.attname
		FROM pg_constraint c
		JOIN pg_class cl ON cl.oid = c.conrelid
		JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = ANY (c.conkey)
		WHERE c.contype = 'f' AND c.confrelid = 'users'::regclass
		ORDER BY 1, 2`)
	require.NoError(t, err)
	defer rows.Close()
	var links []userLink
	for rows.Next() {
		var l userLink
		require.NoError(t, rows.Scan(&l.table, &l.column))
		links = append(links, l)
	}
	require.NoError(t, rows.Err())
	require.NotEmpty(t, links)
	return links
}

func countLinked(t *testing.T, l userLink, userID uuid.UUID) int {
	t.Helper()
	var n int
	require.NoError(t, testDB.QueryRow(context.Background(),
		fmt.Sprintf("SELECT count(*) FROM %q WHERE %q = $1", l.table, l.column), userID).Scan(&n))
	return n
}

// householdContent is what a deleted account leaves in its households for
// the members who stay (PRIVACY.md: content added to a shared household
// stays, no longer linked to a person), plus billing records kept for their
// statutory period. Each row still points at the account's id, which is now
// an anonymous tombstone. Every other link to the account must be gone.
var householdContent = map[string]bool{
	"activity_logs.user_id":                true,
	"attachments.user_id":                  true,
	"billing_subscriptions.user_id":        true,
	"billing_supporter_purchases.user_id":  true,
	"chore_assignments.user_id":            true,
	"chore_assignments.handed_from":        true, // why a housemate holds the turn (plans/072)
	"chore_completions.completed_by":       true,
	"chore_subtasks.ticked_by":             true, // who did that part of the open turn
	"chore_thanks.user_id":                 true, // the housemate keeps their thanks
	"chore_turn_changes.assignee_after":    true, // the household feed
	"chore_turn_changes.assignee_before":   true,
	"chore_turn_changes.changed_by":        true,
	"cleaning_plans.created_by":            true, // who set the household's plan up (plans/076)
	"cleaning_swaps.created_by":            true,
	"collections.user_id":                  true, // only cookbooks shared with a household
	"corrections.user_id":                  true,
	"expense_deletions.deleted_by":         true, // the household feed
	"expense_deletions.payer_id":           true,
	"expense_edits.edited_by":              true,
	"expenses.created_by":                  true,
	"expenses.payer_id":                    true,
	"group_invites.created_by":             true,
	"group_memberships.leave_requested_by": true, // a "Moved out" they asked (D-82)
	"group_memberships.merged_into":        true, // who a lost guest turned out to be (D-83)
	"group_memberships.removed_by":         true,
	"group_memberships.user_id":            true, // ended, so balances keep former members
	"groups.created_by":                    true,
	"household_changes.actor_id":           true, // the household feed (D-82)
	"household_changes.target_user_id":     true,
	"list_items.added_by":                  true,
	"member_claims.claimer_id":             true, // "That was me" history (D-83)
	"member_claims.ended_by":               true,
	"member_claims.guest_id":               true,
	"list_items.checked_by":                true,
	"list_items.claimed_by":                true,
	"meal_plans.cook_user_id":              true,
	"meal_plans.created_by":                true, // the household feed
	"pending_claims.claimed_by":            true,
	"pinwall_posts.user_id":                true,
	"recipe_cooks.user_id":                 true, // the household's cooked history
	"recipes.user_id":                      true, // only recipes the household can open
	"recurring_expenses.payer_id":          true,
	"scan_artifacts.user_id":               true,
	"settlements.created_by":               true,
	"settlements.from_user_id":             true,
	"settlements.to_user_id":               true,
	"splits.user_id":                       true,
}

// seedEverything gives the account one row in every table that links to a
// user, in a household it shares with a housemate.
type accountFixture struct {
	gone, housemate             uuid.UUID
	household                   uuid.UUID
	privateRecipe, sharedRecipe uuid.UUID
	housemateRecipe             uuid.UUID
	ownCookbook, sharedCookbook uuid.UUID
}

func seedEverything(t *testing.T, gone, housemate uuid.UUID) accountFixture {
	t.Helper()
	ctx := context.Background()
	exec := func(q string, args ...any) {
		t.Helper()
		_, err := testDB.Exec(ctx, q, args...)
		require.NoError(t, err, q)
	}
	f := accountFixture{gone: gone, housemate: housemate, household: uuid.New(),
		privateRecipe: uuid.New(), sharedRecipe: uuid.New(), housemateRecipe: uuid.New(),
		ownCookbook: uuid.New(), sharedCookbook: uuid.New()}
	g, u, v := f.household, gone, housemate
	later := time.Now().Add(24 * time.Hour)
	list, item, expense, chore, assignment := uuid.New(), uuid.New(), uuid.New(), uuid.New(), uuid.New()
	conn, cal := uuid.New(), uuid.New()

	exec(`UPDATE users SET avatar_url = 'https://example.com/a.png', language = 'de', time_zone = 'Europe/Berlin',
		last_active_at = now(), guest_last_seen_at = now() WHERE id = $1`, u)
	exec(`INSERT INTO groups (id, name, created_by) VALUES ($1, 'Flat', $2)`, g, u)
	exec(`INSERT INTO group_memberships (group_id, user_id, role, leave_requested_by, leave_requested_at) VALUES ($1, $2, 'admin', NULL, NULL), ($1, $3, 'member', $2, now())`, g, u, v)
	former := uuid.New()
	exec(`INSERT INTO users (id, email, password_hash, first_name, last_name) VALUES ($1, $2, '', 'Former', '')`, former, "former-"+former.String()+"@example.com")
	exec(`INSERT INTO group_memberships (group_id, user_id, role, joined_at, left_at, removed_by) VALUES ($1, $3, 'member', now() - interval '9 days', now() - interval '8 days', $2)`, g, u, former)
	exec(`INSERT INTO household_changes (group_id, kind, actor_id, target_user_id) VALUES ($1, 'member_removed', $2, $2)`, g, u)
	lost := uuid.New()
	exec(`INSERT INTO users (id, email, password_hash, first_name, last_name, is_guest) VALUES ($1, $2, '', 'Happy Otter', '', true)`, lost, "lost-"+lost.String()+"@example.com")
	exec(`INSERT INTO group_memberships (group_id, user_id, role, joined_at, left_at, merged_into) VALUES ($1, $3, 'member', now() - interval '20 days', now() - interval '1 day', $2)`, g, u, lost)
	exec(`INSERT INTO member_claims (group_id, guest_id, claimer_id, ended_at, outcome, ended_by) VALUES ($1, $3, $2, now(), 'merged', $2), ($1, $2, $4, now(), 'refused', $2)`, g, u, lost, v)
	exec(`INSERT INTO group_invites (group_id, code, expires_at, created_by) VALUES ($1, 'DELCODE1', $2, $3)`, g, later, u)
	exec(`INSERT INTO pending_claims (group_id, code, expires_at, claimed_by) VALUES ($1, 'DELCLM1', $2, $3)`, g, later, u)
	exec(`INSERT INTO lists (id, group_id, name, type) VALUES ($1, $2, 'Groceries', 'shopping')`, list, g)
	exec(`INSERT INTO list_items (id, list_id, name, added_by, claimed_by, checked, checked_at, checked_by) VALUES ($1, $2, 'Milk', $3, $3, true, now(), $3)`, item, list, u)
	exec(`INSERT INTO list_notification_batches (group_id, actor_id, list_id, actor_name, list_name, last_item_name) VALUES ($1, $2, $3, 'Ada', 'Groceries', 'Milk')`, g, u, list)
	exec(`INSERT INTO list_notification_follows (list_id, user_id, opened_at, notify) VALUES ($1, $2, now(), true)`, list, u)
	exec(`INSERT INTO activity_notification_batches (group_id, actor_id, n_type, scope_key, actor_name, title, body) VALUES ($1, $2, 'expense_created', 'k', 'Ada', 'Ada paid', 'Groceries')`, g, u)
	exec(`INSERT INTO activity_logs (group_id, user_id, action, entity_type, entity_id) VALUES ($1, $2, 'created', 'list', $3)`, g, u, list)
	exec(`INSERT INTO attachments (group_id, user_id, purpose, object_key) VALUES ($1, $2, 'list_item_photo', 'del/photo.jpg')`, g, u)
	exec(`INSERT INTO scan_artifacts (group_id, user_id) VALUES ($1, $2)`, g, u)
	exec(`INSERT INTO corrections (group_id, user_id, kind) VALUES ($1, $2, 'alias')`, g, u)
	exec(`INSERT INTO pinwall_posts (group_id, user_id, content) VALUES ($1, $2, 'Hello')`, g, u)
	exec(`INSERT INTO expenses (id, group_id, payer_id, amount, description, category, created_by) VALUES ($1, $2, $3, 1000, 'Groceries', 'food', $3)`, expense, g, u)
	exec(`INSERT INTO splits (expense_id, user_id, amount) VALUES ($1, $2, 500), ($1, $3, 500)`, expense, u, v)
	exec(`INSERT INTO expense_edits (expense_id, group_id, edited_by, changed, amount_before, amount_after, currency_before, currency_after) VALUES ($1, $2, $3, '{amount}', 900, 1000, 'EUR', 'EUR')`, expense, g, u)
	exec(`INSERT INTO expense_deletions (expense_id, group_id, description, amount, currency, payer_id, expense_created_at, deleted_by) VALUES ($1, $2, 'Pizza', 1500, 'EUR', $3, now(), $3)`, uuid.New(), g, u)
	exec(`INSERT INTO settlements (group_id, from_user_id, to_user_id, amount, created_by) VALUES ($1, $2, $3, 500, $2), ($1, $3, $2, 200, $3)`, g, u, v)
	exec(`INSERT INTO recurring_expenses (group_id, payer_id, amount, description, category, frequency, next_due) VALUES ($1, $2, 1000, 'Rent', 'housing', 'monthly', $3)`, g, u, later)
	exec(`INSERT INTO chores (id, group_id, name, rotation_type, frequency) VALUES ($1, $2, 'Dishes', 'fixed', 'weekly')`, chore, g)
	exec(`INSERT INTO chore_assignments (id, chore_id, user_id, status, completed_at) VALUES ($1, $2, $3, 'completed', now())`, assignment, chore, u)
	exec(`INSERT INTO chore_completions (assignment_id, completed_by, group_id) VALUES ($1, $2, $3)`, assignment, u, g)
	exec(`INSERT INTO chore_subtasks (chore_id, title, completed, ticked_by, ticked_at) VALUES ($1, 'Rinse', true, $2, now())`, chore, u)
	exec(`WITH done AS (INSERT INTO chore_assignments (chore_id, user_id, status, completed_at) VALUES ($1, $2, 'completed', now()) RETURNING id)
		INSERT INTO chore_thanks (assignment_id, user_id, group_id) SELECT id, $3, $4 FROM done`, chore, v, u, g)
	// A turn passed to the housemate while the account was away (plans/072).
	exec(`INSERT INTO chore_assignments (chore_id, user_id, status, handed_from, handed_reason) VALUES ($1, $2, 'pending', $3, 'away')`, chore, v, u)
	exec(`INSERT INTO chore_turn_changes (group_id, chore_id, kind, changed_by, assignee_before, assignee_after) VALUES ($1, $2, 'handed_on', $3, $3, $3)`, g, chore, u)
	// The household's cleaning plan (plans/076); who leaves its rota when an
	// account goes is TestCleaning_AnAccountIsDeleted's.
	plan := uuid.New()
	exec(`INSERT INTO cleaning_plans (id, group_id, people, week_on, swaps_on, created_by) VALUES ($1, $2, ARRAY[$3, $4]::uuid[], CURRENT_DATE, CURRENT_DATE + 7, $3)`, plan, g, u, v)
	exec(`INSERT INTO cleaning_swaps (id, plan_id, week_on, a, b, created_by) VALUES ($1, $2, CURRENT_DATE, $3, $4, $3)`, uuid.New(), plan, u, v)
	exec(`INSERT INTO recipes (id, user_id, title, visibility) VALUES ($1, $2, 'Secret soup', 'private')`, f.privateRecipe, u)
	exec(`INSERT INTO recipes (id, user_id, group_id, title, visibility) VALUES ($1, $2, $3, 'Shared stew', 'household')`, f.sharedRecipe, u, g)
	exec(`INSERT INTO recipes (id, user_id, title, visibility) VALUES ($1, $2, 'Housemate pie', 'private')`, f.housemateRecipe, v)
	exec(`INSERT INTO recipe_shares (recipe_id, shared_with_user_id) VALUES ($1, $2)`, f.housemateRecipe, u)
	exec(`INSERT INTO meal_plans (group_id, date, recipe_id, cook_user_id, created_by) VALUES ($1, CURRENT_DATE, $2, $3, $3)`, g, f.sharedRecipe, u)
	// The line is for the dinner and the chore (plans/072 threads).
	exec(`UPDATE list_items SET for_chore_id = $2, for_meal_plan_id = (SELECT id FROM meal_plans WHERE group_id = $3 LIMIT 1) WHERE id = $1`, item, chore, g)
	exec(`INSERT INTO recipe_cooks (id, group_id, recipe_id, user_id, cooked_at) VALUES ($1, $2, $3, $4, now()), ($5, $2, $6, $4, now())`,
		uuid.New(), g, f.sharedRecipe, u, uuid.New(), f.privateRecipe)
	exec(`INSERT INTO collections (id, user_id, name) VALUES ($1, $2, 'Mine')`, f.ownCookbook, u)
	exec(`INSERT INTO collections (id, user_id, group_id, name) VALUES ($1, $2, $3, 'Ours')`, f.sharedCookbook, u, g)
	exec(`INSERT INTO collection_recipes (collection_id, recipe_id) VALUES ($1, $2)`, f.ownCookbook, f.privateRecipe)
	exec(`INSERT INTO chat_sessions (user_id, title) VALUES ($1, 'Dinner ideas')`, u)
	exec(`INSERT INTO notifications (user_id, type, title, body) VALUES ($1, 'chore_due', 'Dishes', 'Due today')`, u)
	exec(`INSERT INTO notification_preferences (user_id, group_id) VALUES ($1, $2)`, u, g)
	exec(`INSERT INTO auth_sessions (jti, user_id, expires_at, family_id) VALUES ($1, $2, $3, $4)`, uuid.NewString(), u, later, uuid.New())
	exec(`INSERT INTO password_reset_tokens (user_id, token_hash, expires_at) VALUES ($1, 'del-reset', $2)`, u, later)
	exec(`INSERT INTO letters (id, kind, user_id, useful_until) VALUES (gen_random_uuid(), 'reset', $1, $2)`, u, later)
	exec(`INSERT INTO email_verification_tokens (user_id, token_hash, expires_at) VALUES ($1, 'del-verify', $2)`, u, later)
	exec(`INSERT INTO oauth_accounts (user_id, provider, provider_user_id) VALUES ($1, 'google', 'del-google-1')`, u)
	exec(`INSERT INTO oauth_handoffs (code_hash, user_id, expires_at) VALUES ('del-handoff', $1, $2)`, u, later)
	exec(`INSERT INTO device_tokens (user_id, platform, token) VALUES ($1, 'android', 'del-fcm')`, u)
	exec(`INSERT INTO push_subscriptions (user_id, endpoint, p256dh, auth) VALUES ($1, 'https://push.example/del', 'p', 'a')`, u)
	exec(`INSERT INTO integration_credentials (user_id, name, token_prefix, token_hash, kind, device_id, expires_at, push_token, last_used_ip)
		VALUES ($1, 'Phone widgets', 'mlw_', 'del-widget', 'widget', 'device-1', $2, 'apns-widget-token', '203.0.113.7')`, u, later)
	exec(`INSERT INTO request_idempotency (user_id, idempotency_key, request_hash) VALUES ($1, 'del-key', 'h')`, u)
	exec(`INSERT INTO people_labels (user_id, label, note, set_by) VALUES ($1, 'ours', 'Helps with the texts', 'team@example.com')`, u)
	exec(`INSERT INTO product_events (occurred_at, name, user_id) VALUES (now(), 'home_viewed', $1)`, u)
	exec(`INSERT INTO onboarding_email_sends (user_id, step) VALUES ($1, 'welcome')`, u)
	exec(`INSERT INTO reengagement_email_sends (user_id, inactive_since) VALUES ($1, now())`, u)
	exec(`INSERT INTO billing_subscriptions (id, user_id, provider_subscription_id, provider_customer_id, product_id, status) VALUES ($1, $2, 'del-sub', 'del-cus', 'prod', 'canceled')`, uuid.New(), u)
	exec(`INSERT INTO billing_supporter_purchases (id, user_id, provider_order_id, product_id, status) VALUES ($1, $2, 'del-order', 'prod', 'paid')`, uuid.New(), u)
	exec(`INSERT INTO calendar_connections (id, user_id, kind, name, device_id) VALUES ($1, $2, 'device', 'Phone', 'device-1')`, conn, u)
	exec(`INSERT INTO external_calendars (id, connection_id, user_id, external_id, name) VALUES ($1, $2, $3, 'work', 'Work')`, cal, conn, u)
	exec(`INSERT INTO external_calendar_shares (calendar_id, group_id, visibility) VALUES ($1, $2, 'details')`, cal, g)
	exec(`INSERT INTO external_events (calendar_id, user_id, external_uid, starts_at, ends_at, title) VALUES ($1, $2, 'ev1', now(), now() + interval '1 hour', 'Dentist')`, cal, u)
	exec(`INSERT INTO external_event_overrides (user_id, calendar_id, external_uid, visibility) VALUES ($1, $2, 'ev1', 'hidden')`, u, cal)
	exec(`INSERT INTO member_away (group_id, user_id, starts_on, ends_on) VALUES ($1, $2, CURRENT_DATE, CURRENT_DATE + 7)`, g, u)
	section := uuid.New()
	exec(`INSERT INTO household_sections (id, group_id, name) VALUES ($1, $2, 'Kitchen 2')`, section, g)
	exec(`INSERT INTO household_section_members (section_id, user_id) VALUES ($1, $2)`, section, u)
	return f
}

// Deleting an account removes everything personal: every link to the
// account outside the household content it leaves behind, and every
// personal field on the account itself. The seed covers each table that
// links to a user, so a new table fails here until deletion handles it.
func TestAccountDeletion_LeavesNothingPersonal(t *testing.T) {
	clearTables(t)
	authRouter, _ := newAuthRouter(t)
	gone := createTestUser(t, "del-gone@example.com", "Password123!")
	housemate := createTestUser(t, "del-stays@example.com", "Password123!")
	f := seedEverything(t, gone.ID, housemate.ID)
	links := requireSeededEverywhere(t, gone.ID)

	requireStatus(t, execRequest(t, authRouter, "DELETE", "/api/v1/auth/me", nil, generateTestToken(gone.ID)), http.StatusNoContent)

	requireNothingPersonal(t, links, f)
}

// A guest the cleanup job retires after its locked grace period is
// anonymized exactly like a deleted account.
func TestAccountDeletion_RetiredGuestLeavesNothingPersonal(t *testing.T) {
	clearTables(t)
	guest := createTestUser(t, "del-guest@example.com", "Password123!")
	housemate := createTestUser(t, "del-guest-stays@example.com", "Password123!")
	f := seedEverything(t, guest.ID, housemate.ID)
	links := requireSeededEverywhere(t, guest.ID)
	_, err := testDB.Exec(context.Background(), `
		UPDATE users SET is_guest = TRUE, is_active = FALSE, guest_locked_at = now() - interval '181 days'
		WHERE id = $1`, guest.ID)
	require.NoError(t, err)

	jobs.NewGuestCleanup(testDB, logger.New("test")).Run()

	requireNothingPersonal(t, links, f)
}

func requireSeededEverywhere(t *testing.T, userID uuid.UUID) []userLink {
	t.Helper()
	links := userLinks(t)
	for _, l := range links {
		require.NotZero(t, countLinked(t, l, userID), "seedEverything has no row in %s: add one, and decide whether deleting an account keeps it", l)
	}
	return links
}

func requireNothingPersonal(t *testing.T, links []userLink, f accountFixture) {
	t.Helper()
	ctx := context.Background()
	var left []string
	for _, l := range links {
		if !householdContent[l.String()] && countLinked(t, l, f.gone) > 0 {
			left = append(left, l.String())
		}
	}
	require.Empty(t, left, "personal rows survive account deletion")

	var (
		email, password, first, last     string
		avatar, language, timeZone       *string
		lastActive, guestSeen, deletedAt *time.Time
		active, tips                     bool
	)
	require.NoError(t, testDB.QueryRow(ctx, `
		SELECT email, password_hash, first_name, last_name, avatar_url, language, time_zone,
		       last_active_at, guest_last_seen_at, deleted_at, is_active, tips_emails_enabled
		FROM users WHERE id = $1`, f.gone).Scan(&email, &password, &first, &last, &avatar, &language, &timeZone,
		&lastActive, &guestSeen, &deletedAt, &active, &tips))
	require.Equal(t, "deleted+"+f.gone.String()+"@deleted.invalid", email)
	require.Empty(t, password)
	require.Empty(t, first)
	require.Empty(t, last)
	require.Nil(t, avatar)
	require.Nil(t, language)
	require.Nil(t, timeZone)
	require.Nil(t, lastActive)
	require.Nil(t, guestSeen)
	require.NotNil(t, deletedAt)
	require.False(t, active)
	require.False(t, tips)

	exists := func(q string, args ...any) bool {
		var ok bool
		require.NoError(t, testDB.QueryRow(ctx, "SELECT EXISTS ("+q+")", args...).Scan(&ok))
		return ok
	}
	require.False(t, exists(`SELECT 1 FROM recipes WHERE id = $1`, f.privateRecipe), "a private recipe nobody else can open is the account's own")
	require.True(t, exists(`SELECT 1 FROM recipes WHERE id = $1`, f.sharedRecipe), "a household recipe stays with the household")
	require.True(t, exists(`SELECT 1 FROM meal_plans WHERE recipe_id = $1`, f.sharedRecipe), "the household's meal plan keeps its recipe")
	require.True(t, exists(`SELECT 1 FROM recipe_cooks WHERE recipe_id = $1`, f.sharedRecipe), "the household keeps what it cooked")
	require.False(t, exists(`SELECT 1 FROM recipe_cooks WHERE recipe_id = $1`, f.privateRecipe), "a cook of the account's own recipe goes with it")
	require.True(t, exists(`SELECT 1 FROM recipes WHERE id = $1`, f.housemateRecipe), "a housemate's recipe shared with the account stays the housemate's")
	require.False(t, exists(`SELECT 1 FROM collections WHERE id = $1`, f.ownCookbook))
	require.True(t, exists(`SELECT 1 FROM collections WHERE id = $1`, f.sharedCookbook))
	require.False(t, exists(`SELECT 1 FROM group_memberships WHERE user_id = $1 AND left_at IS NULL`, f.gone), "the account leaves its households")
	require.True(t, exists(`SELECT 1 FROM splits WHERE user_id = $1`, f.housemate), "the housemate's money is untouched")
}

// The export holds the person's own data and their household's content as
// they see it in the app, and none of the secrets, housemates' private
// things or other households.
func TestDataExport_EverythingTheirsAndNoSecrets(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	authRouter, _ := newAuthRouter(t)
	me := createTestUser(t, "export-me@example.com", "Password123!")
	housemate := createTestUser(t, "export-housemate@example.com", "Password123!")
	outsider := createTestUser(t, "export-outsider@example.com", "Password123!")
	seedEverything(t, me.ID, housemate.ID)
	exec := func(q string, args ...any) {
		t.Helper()
		_, err := testDB.Exec(ctx, q, args...)
		require.NoError(t, err, q)
	}
	elsewhere := uuid.New()
	exec(`INSERT INTO groups (id, name, created_by) VALUES ($1, 'Elsewhere', $2)`, elsewhere, outsider.ID)
	exec(`INSERT INTO group_memberships (group_id, user_id, role) VALUES ($1, $2, 'admin')`, elsewhere, outsider.ID)
	exec(`INSERT INTO lists (group_id, name, type) VALUES ($1, 'Outsider list', 'shopping')`, elsewhere)
	exec(`INSERT INTO recipes (user_id, title, visibility) VALUES ($1, 'Housemate secret', 'private')`, housemate.ID)
	var passwordHash string
	require.NoError(t, testDB.QueryRow(ctx, `SELECT password_hash FROM users WHERE id = $1`, me.ID).Scan(&passwordHash))

	rec := execRequest(t, authRouter, "GET", "/api/v1/auth/me/export", nil, generateTestToken(me.ID))
	requireStatus(t, rec, http.StatusOK)
	require.Contains(t, rec.Header().Get("Content-Disposition"), "attachment")
	body := rec.Body.String()
	for _, secret := range []string{passwordHash, "del-widget", "apns-widget-token", "del-fcm", "push.example", "del-reset", "del-verify", "del-handoff"} {
		require.NotContains(t, body, secret)
	}
	for _, notMine := range []string{"Outsider list", "Elsewhere", "Housemate secret", "export-housemate@example.com"} {
		require.NotContains(t, body, notMine)
	}

	type named struct {
		Name  string `json:"name"`
		Title string `json:"title"`
	}
	var export struct {
		Format  string `json:"format"`
		Account struct {
			Email        string  `json:"email"`
			PasswordHash *string `json:"password_hash"`
		} `json:"account"`
		Recipes        []named `json:"recipes"`
		CalendarEvents []named `json:"calendar_events"`
		Notifications  []named `json:"notifications"`
		Integrations   []named `json:"integrations"`
		SignInMethods  []struct {
			Provider string `json:"provider"`
		} `json:"sign_in_methods"`
		Households []struct {
			Household named `json:"household"`
			Members   []struct {
				UserID uuid.UUID `json:"user_id"`
			} `json:"members"`
			Lists []struct {
				Name  string  `json:"name"`
				Items []named `json:"items"`
			} `json:"lists"`
			Expenses []struct {
				Description string `json:"description"`
				Splits      []struct {
					Amount int64 `json:"amount"`
				} `json:"splits"`
			} `json:"expenses"`
			Chores      []named `json:"chores"`
			PinwallNote []struct {
				Content string `json:"content"`
			} `json:"pinwall_notes"`
		} `json:"households"`
	}
	parseJSONResponse(t, rec, &export)
	require.Equal(t, "mitlist-export", export.Format)
	require.Equal(t, me.Email, export.Account.Email)
	require.Nil(t, export.Account.PasswordHash)
	require.ElementsMatch(t, []named{{Title: "Secret soup"}, {Title: "Shared stew"}}, export.Recipes)
	require.Equal(t, []named{{Title: "Dentist"}}, export.CalendarEvents)
	require.Equal(t, []named{{Title: "Dishes"}}, export.Notifications)
	require.Equal(t, []named{{Name: "Phone widgets"}}, export.Integrations)
	require.Len(t, export.SignInMethods, 1)
	require.Equal(t, "google", export.SignInMethods[0].Provider)

	require.Len(t, export.Households, 1)
	h := export.Households[0]
	require.Equal(t, "Flat", h.Household.Name)
	// Everyone who lived there: the former housemate and the merged guest
	// too.
	require.Len(t, h.Members, 4)
	require.Len(t, h.Lists, 1)
	require.Equal(t, "Groceries", h.Lists[0].Name)
	require.Equal(t, []named{{Name: "Milk"}}, h.Lists[0].Items)
	require.Len(t, h.Expenses, 1)
	require.Equal(t, "Groceries", h.Expenses[0].Description)
	require.Len(t, h.Expenses[0].Splits, 2)
	require.Equal(t, []named{{Name: "Dishes"}}, h.Chores)
	require.Len(t, h.PinwallNote, 1)
	require.Equal(t, "Hello", h.PinwallNote[0].Content)
}

// Each export reads every household the person is in, whole. A few a day is
// what a person needs; a loop of them is load on everyone's database.
func TestDataExport_ALoopOfExportsIsRefused(t *testing.T) {
	clearTables(t)
	authRouter, _ := newAuthRouter(t)
	me := createTestUser(t, "export-loop@example.com", "Password123!")
	token := generateTestToken(me.ID)
	for i := 0; i < 3; i++ {
		requireStatus(t, execRequest(t, authRouter, "GET", "/api/v1/auth/me/export", nil, token), http.StatusOK)
	}
	rec := execRequest(t, authRouter, "GET", "/api/v1/auth/me/export", nil, token)
	requireStatus(t, rec, http.StatusTooManyRequests)
	require.NotEmpty(t, rec.Header().Get("Retry-After"))

	other := createTestUser(t, "export-other@example.com", "Password123!")
	requireStatus(t, execRequest(t, authRouter, "GET", "/api/v1/auth/me/export", nil, generateTestToken(other.ID)), http.StatusOK)
}
