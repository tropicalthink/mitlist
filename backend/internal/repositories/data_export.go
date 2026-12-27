package repositories

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"
	"time"

	"github.com/google/uuid"
)

// DataExportRepository reads what one person may take with them (GDPR
// Art. 15 and 20): their account and everything tied to it, and each
// household they are in as the app shows it to them. Secrets (password and
// token hashes, push tokens, encrypted calendar links, share links) are left
// out.
type DataExportRepository struct {
	db DBTX
}

// NewDataExportRepository builds the export reader.
func NewDataExportRepository(db DBTX) *DataExportRepository {
	return &DataExportRepository{db: db}
}

// exportSection is one key of the export and the query that fills it with a
// single JSON value. In a personal section $1 is the person's id; in a
// household section $1 is the household's id and $2, where used, the
// person's.
type exportSection struct {
	key   string
	query string
}

// arrayOf aggregates one JSON object per row of from (which names its own
// WHERE) into an array, ordered by order.
func arrayOf(object, from, order string) string {
	return "SELECT coalesce(jsonb_agg(" + object + " ORDER BY " + order + "), '[]'::jsonb) FROM " + from
}

func nested(object, from, order string) string {
	return "(" + arrayOf(object, from, order) + ")"
}

var recipeWithParts = `(to_jsonb(r) - ARRAY['user_id', 'share_token', 'share_token_created_at']) || jsonb_build_object(
	'ingredients', ` + nested("to_jsonb(i) - 'recipe_id'", "recipe_ingredients i WHERE i.recipe_id = r.id", "i.position, i.id") + `,
	'steps', ` + nested("to_jsonb(s) - 'recipe_id'", "recipe_steps s WHERE s.recipe_id = r.id", "s.position, s.id") + `)`

var personalSections = []exportSection{
	{"account", `SELECT to_jsonb(u) - ARRAY['password_hash', 'auth_valid_after', 'deleted_at'] FROM users u WHERE u.id = $1 AND u.deleted_at IS NULL`},
	{"memberships", arrayOf(`(to_jsonb(gm) - 'user_id') || jsonb_build_object('household_name', g.name)`,
		"group_memberships gm JOIN groups g ON g.id = gm.group_id WHERE gm.user_id = $1", "gm.joined_at, gm.id")},
	{"sign_in_methods", arrayOf("jsonb_build_object('provider', o.provider, 'provider_user_id', o.provider_user_id)",
		"oauth_accounts o WHERE o.user_id = $1", "o.provider, o.id")},
	{"sessions", arrayOf("jsonb_build_object('created_at', s.created_at, 'expires_at', s.expires_at, 'revoked_at', s.revoked_at)",
		"auth_sessions s WHERE s.user_id = $1", "s.created_at, s.jti")},
	{"push_devices", arrayOf("jsonb_build_object('platform', d.platform, 'created_at', d.created_at)",
		"device_tokens d WHERE d.user_id = $1", "d.created_at, d.id")},
	{"web_push_subscriptions", arrayOf("jsonb_build_object('created_at', p.created_at)",
		"push_subscriptions p WHERE p.user_id = $1", "p.created_at, p.id")},
	{"integrations", arrayOf("to_jsonb(c) - ARRAY['user_id', 'token_hash', 'token_prefix', 'push_token']",
		"integration_credentials c WHERE c.user_id = $1", "c.created_at, c.id")},
	{"notification_preferences", arrayOf("to_jsonb(p) - 'user_id'", "notification_preferences p WHERE p.user_id = $1", "p.created_at, p.id")},
	{"notifications", arrayOf("to_jsonb(n) - 'user_id'", "notifications n WHERE n.user_id = $1", "n.created_at, n.id")},
	{"list_notification_follows", arrayOf("to_jsonb(f) - 'user_id'", "list_notification_follows f WHERE f.user_id = $1", "f.list_id")},
	{"calendar_connections", arrayOf("to_jsonb(c) - ARRAY['user_id', 'ics_url_encrypted', 'http_etag', 'http_last_modified', 'content_hash']",
		"calendar_connections c WHERE c.user_id = $1", "c.created_at, c.id")},
	{"calendars", arrayOf("to_jsonb(c) - 'user_id'", "external_calendars c WHERE c.user_id = $1", "c.created_at, c.id")},
	{"calendar_shares", arrayOf("to_jsonb(s)",
		"external_calendar_shares s JOIN external_calendars c ON c.id = s.calendar_id WHERE c.user_id = $1", "s.created_at, s.calendar_id, s.group_id")},
	{"calendar_events", arrayOf("to_jsonb(e) - 'user_id'", "external_events e WHERE e.user_id = $1", "e.starts_at, e.id")},
	{"calendar_event_choices", arrayOf("to_jsonb(o) - 'user_id'", "external_event_overrides o WHERE o.user_id = $1", "o.updated_at, o.calendar_id, o.external_uid")},
	{"recipes", arrayOf(recipeWithParts, "recipes r WHERE r.user_id = $1", "r.created_at, r.id")},
	{"cookbooks", arrayOf(`(to_jsonb(c) - 'user_id') || jsonb_build_object('recipe_ids', `+
		nested("cr.recipe_id", "collection_recipes cr WHERE cr.collection_id = c.id", "cr.added_at, cr.recipe_id")+")",
		"collections c WHERE c.user_id = $1", "c.created_at, c.id")},
	{"cooked", arrayOf("to_jsonb(c) - 'user_id'", "recipe_cooks c WHERE c.user_id = $1", "c.cooked_at, c.id")},
	// What the service's team wrote about them, and when it looked at or did
	// something to the account; not who of the team (internal/people).
	{"team_label", arrayOf("jsonb_build_object('label', l.label, 'note', l.note, 'set_at', l.set_at)",
		"people_labels l WHERE l.user_id = $1", "l.set_at")},
	{"team_visits", arrayOf("jsonb_build_object('at', p.at, 'action', p.action, 'why', p.why, 'outcome', p.outcome)",
		"people_log p WHERE p.person_id = $1", "p.at, p.id")},
	{"usage_events", arrayOf("to_jsonb(e) - 'user_id'", "product_events e WHERE e.user_id = $1", "e.occurred_at, e.id")},
	{"subscriptions", arrayOf("to_jsonb(b) - 'user_id'", "billing_subscriptions b WHERE b.user_id = $1", "b.created_at, b.id")},
	{"supporter_purchases", arrayOf("to_jsonb(b) - 'user_id'", "billing_supporter_purchases b WHERE b.user_id = $1", "b.created_at, b.id")},
}

// householdSections are a household's content as its members see it.
// Housemates appear by name only; their own calendars and private recipes
// are theirs and stay out.
var householdSections = []exportSection{
	{"household", `SELECT to_jsonb(g) - ARRAY['storage_used_bytes', 'storage_reserved_bytes'] FROM groups g WHERE g.id = $1`},
	{"members", arrayOf(`jsonb_build_object('user_id', gm.user_id, 'first_name', u.first_name, 'last_name', u.last_name,
		'role', gm.role, 'joined_at', gm.joined_at, 'left_at', gm.left_at)`,
		"group_memberships gm JOIN users u ON u.id = gm.user_id WHERE gm.group_id = $1", "gm.joined_at, gm.id")},
	{"lists", arrayOf("to_jsonb(l) || jsonb_build_object('items', "+
		nested("to_jsonb(i)", "list_items i WHERE i.list_id = l.id AND i.deleted_at IS NULL", "i.position, i.created_at, i.id")+")",
		"lists l WHERE l.group_id = $1", "l.created_at, l.id")},
	{"expenses", arrayOf("to_jsonb(e) || jsonb_build_object('splits', "+
		nested("to_jsonb(s) - 'expense_id'", "splits s WHERE s.expense_id = e.id", "s.user_id, s.id")+")",
		"expenses e WHERE e.group_id = $1", "e.date, e.created_at, e.id")},
	{"expense_edits", arrayOf("to_jsonb(x)", "expense_edits x WHERE x.group_id = $1", "x.edited_at, x.id")},
	{"expense_categories", arrayOf("to_jsonb(c)", "expense_categories c WHERE c.group_id = $1", "c.name, c.id")},
	{"recurring_expenses", arrayOf("to_jsonb(r)", "recurring_expenses r WHERE r.group_id = $1", "r.created_at, r.id")},
	{"settlements", arrayOf("to_jsonb(s)", "settlements s WHERE s.group_id = $1", "s.created_at, s.id")},
	{"chores", arrayOf("to_jsonb(c) || jsonb_build_object('turns', "+
		nested("to_jsonb(a) - 'chore_id'", "chore_assignments a WHERE a.chore_id = c.id", "a.assigned_at, a.id")+", 'subtasks', "+
		nested("to_jsonb(s) - 'chore_id'", "chore_subtasks s WHERE s.chore_id = c.id", "s.position, s.id")+")",
		"chores c WHERE c.group_id = $1", "c.created_at, c.id")},
	{"chore_completions", arrayOf("to_jsonb(c)", "chore_completions c WHERE c.group_id = $1", "c.completed_at, c.id")},
	{"chore_thanks", arrayOf("to_jsonb(t) - 'group_id'", "chore_thanks t WHERE t.group_id = $1", "t.created_at, t.assignment_id, t.user_id")},
	{"cleaning_plans", arrayOf("to_jsonb(p) - 'group_id' || jsonb_build_object('swaps', "+
		nested("to_jsonb(s) - 'plan_id'", "cleaning_swaps s WHERE s.plan_id = p.id", "s.created_at, s.id")+")",
		"cleaning_plans p WHERE p.group_id = $1", "p.created_at, p.id")},
	{"meal_plans", arrayOf("to_jsonb(m)", "meal_plans m WHERE m.group_id = $1", "m.date, m.slot, m.id")},
	{"recipes", arrayOf(recipeWithParts,
		"recipes r WHERE "+recipeSharedWithGroup("r", "$1")+" AND r.user_id <> $2", "r.created_at, r.id")},
	{"cookbooks", arrayOf(`to_jsonb(c) || jsonb_build_object('recipe_ids', `+
		nested("cr.recipe_id", "collection_recipes cr WHERE cr.collection_id = c.id", "cr.added_at, cr.recipe_id")+")",
		"collections c WHERE c.group_id = $1 AND c.user_id <> $2", "c.created_at, c.id")},
	{"pinwall_notes", arrayOf("to_jsonb(p)", "pinwall_posts p WHERE p.group_id = $1", "p.created_at, p.id")},
	{"shopping_locations", arrayOf("to_jsonb(s)", "shopping_locations s WHERE s.group_id = $1", "s.sort_order, s.id")},
}

// Export is one person's data: the account's own sections at the top level
// and one entry per household they are a member of now.
func (r *DataExportRepository) Export(ctx context.Context, userID uuid.UUID, now time.Time) (map[string]any, error) {
	out := map[string]any{"format": "mitlist-export", "version": 1, "exported_at": now.UTC()}
	for _, s := range personalSections {
		v, err := r.section(ctx, s, userID)
		if err != nil {
			return nil, err
		}
		out[s.key] = v
	}
	if out["account"].(json.RawMessage) == nil {
		return nil, fmt.Errorf("export: user %s not found", userID)
	}

	rows, err := r.db.Query(ctx, `SELECT group_id FROM group_memberships WHERE user_id = $1 AND left_at IS NULL ORDER BY joined_at, group_id`, userID)
	if err != nil {
		return nil, err
	}
	var groupIDs []uuid.UUID
	for rows.Next() {
		var id uuid.UUID
		if err := rows.Scan(&id); err != nil {
			rows.Close()
			return nil, err
		}
		groupIDs = append(groupIDs, id)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		return nil, err
	}
	households := make([]map[string]any, 0, len(groupIDs))
	for _, groupID := range groupIDs {
		h := map[string]any{}
		for _, s := range householdSections {
			args := []any{groupID}
			if strings.Contains(s.query, "$2") {
				args = append(args, userID)
			}
			v, err := r.section(ctx, s, args...)
			if err != nil {
				return nil, err
			}
			h[s.key] = v
		}
		households = append(households, h)
	}
	out["households"] = households
	return out, nil
}

func (r *DataExportRepository) section(ctx context.Context, s exportSection, args ...any) (json.RawMessage, error) {
	var v json.RawMessage
	if err := r.db.QueryRow(ctx, s.query, args...).Scan(&v); err != nil {
		if isNoRows(err) {
			return nil, nil
		}
		return nil, fmt.Errorf("export %s: %w", s.key, err)
	}
	return v, nil
}
