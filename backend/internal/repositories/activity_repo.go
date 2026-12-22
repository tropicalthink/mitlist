package repositories

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/models"
)

// ActivityRepository aggregates recent events from multiple tables.
type ActivityRepository struct {
	pool DBTX
}

// NewActivityRepository creates a new ActivityRepository.
func NewActivityRepository(pool DBTX) *ActivityRepository {
	return &ActivityRepository{pool: pool}
}

// ListActivity returns a page of the household's feed, newest first: list
// items added and ticked off, expenses made, edited and deleted, payments,
// chores done and turns changed, meal plans, recipes, pinwall notes, and
// members joining and leaving. The kinds an older app would print raw
// (models.ActivityKinds) are read only when asked for.
//
// The creator's own membership from the moment the household was made is
// not a "joined". An item deleted from its list is no longer news as an
// add; a tick stays (ticked items are cleared away as a matter of course).
// A deleted expense keeps its "added" line and its edits (expense_deletions
// holds what it was). A recipe is a household event only once it is shared
// with the household, so every member can open what the feed lists; a
// planned meal whose recipe is not shared with it carries no title, nor do
// leftovers and eating out (every app reads an untitled plan as "updated
// the meal plan").
//
// Each source contributes only its own newest Limit rows from q.Before on,
// read from an index in that order, so the cost follows Limit, not the
// household's history. Events at the same instant are ordered by type, then
// id.
func (r *ActivityRepository) ListActivity(ctx context.Context, groupID uuid.UUID, q models.ActivityQuery) ([]models.ActivityEvent, error) {
	limit := q.Limit
	if limit <= 0 {
		limit = 10
	}
	args := []any{groupID, limit}
	// upTo keeps a source to rows at or before the cursor, so its index scan
	// starts there; the outer query drops the cursor's own instant's rows
	// that come before it.
	upTo := func(column string) string { return "" }
	outer := ""
	if q.Before != nil {
		args = append(args, q.Before.At, string(q.Before.Type), q.Before.ID)
		upTo = func(column string) string { return " AND " + column + " <= $3" }
		outer = `WHERE events.created_at < $3 OR (events.created_at = $3 AND (events.type, events.id) > ($4::text, $5::text))`
	}

	// Joins are named in full: with household_only they are the first source,
	// which names the columns.
	joined := `(SELECT jm.id::text AS id, 'member_joined' AS type, COALESCE(NULLIF(TRIM(ju.first_name), ''), '') AS title, jm.joined_at AS created_at, jm.user_id AS user_id, jm.group_id AS group_id, 'member' AS entity_type, jm.user_id::text AS entity_id,
			CASE WHEN jm.first_joined_at IS NOT NULL THEN 'rejoined' END AS context, NULL::text AS change, NULL::bigint AS amount, NULL::text AS currency, NULL::uuid AS target_user_id, NULL::timestamptz AS due_at
		FROM group_memberships jm
		JOIN groups jg ON jg.id = jm.group_id
		JOIN users ju ON ju.id = jm.user_id
		WHERE jm.group_id = $1
		  AND NOT (jm.user_id = jg.created_by AND jm.joined_at <= jg.created_at + INTERVAL '1 minute')` + upTo("jm.joined_at") + `
		ORDER BY jm.joined_at DESC, jm.id
		LIMIT $2)`
	sources := []string{
		`(SELECT li.id::text, 'list_item_added' as type, li.name as title, li.created_at, li.added_by as user_id, l.group_id, 'list' as entity_type, l.id::text as entity_id, l.name as context, NULL::text as change,
		        NULL::bigint as amount, NULL::text as currency, NULL::uuid as target_user_id, NULL::timestamptz as due_at
		FROM lists l
		CROSS JOIN LATERAL (
			SELECT id, name, created_at, added_by
			FROM list_items
			WHERE list_id = l.id AND deleted_at IS NULL` + upTo("created_at") + `
			ORDER BY created_at DESC, id
			LIMIT $2
		) li
		WHERE l.group_id = $1
		ORDER BY li.created_at DESC, li.id
		LIMIT $2)`,
		`(SELECT id::text, 'expense_created', description, created_at, payer_id, group_id, 'expense', id::text, NULL::text, NULL::text, NULL::bigint, NULL::text, NULL::uuid, NULL::timestamptz
		FROM expenses
		WHERE group_id = $1` + upTo("created_at") + `
		ORDER BY created_at DESC, id
		LIMIT $2)`,
		// A deleted expense was still added: its line stays where it was.
		`(SELECT expense_id::text, 'expense_created', description, expense_created_at, payer_id, group_id, 'expense', expense_id::text, NULL::text, NULL::text, NULL::bigint, NULL::text, NULL::uuid, NULL::timestamptz
		FROM expense_deletions
		WHERE group_id = $1` + upTo("expense_created_at") + `
		ORDER BY expense_created_at DESC, id
		LIMIT $2)`,
		`(SELECT ee.id::text, 'expense_edited', COALESCE(e.description, d.description), ee.edited_at, ee.edited_by, ee.group_id, 'expense', ee.expense_id::text, NULL::text,
		        json_build_object('changed', ee.changed, 'amount_before', ee.amount_before, 'amount_after', ee.amount_after,
		                          'currency', ee.currency_after,
		                          'currency_before', NULLIF(ee.currency_before, ee.currency_after))::text,
		        NULL::bigint, NULL::text, NULL::uuid, NULL::timestamptz
		FROM (
			SELECT id, expense_id, group_id, edited_by, edited_at, changed, amount_before, amount_after, currency_before, currency_after
			FROM expense_edits
			WHERE group_id = $1` + upTo("edited_at") + `
			ORDER BY edited_at DESC, id
			LIMIT $2
		) ee
		LEFT JOIN expenses e ON e.id = ee.expense_id
		LEFT JOIN LATERAL (
			SELECT description FROM expense_deletions WHERE expense_id = ee.expense_id ORDER BY deleted_at DESC LIMIT 1
		) d ON true
		WHERE e.id IS NOT NULL OR d.description IS NOT NULL)`,
		`(SELECT c.id::text, 'chore_completed', ch.name, c.completed_at as created_at, c.completed_by as user_id, ch.group_id, 'chore', ch.id::text, NULL::text, NULL::text, NULL::bigint, NULL::text, NULL::uuid, NULL::timestamptz
		FROM (
			SELECT id, assignment_id, completed_at, completed_by
			FROM chore_completions
			WHERE group_id = $1` + upTo("completed_at") + `
			ORDER BY completed_at DESC, id
			LIMIT $2
		) c
		JOIN chore_assignments a ON a.id = c.assignment_id
		JOIN chores ch ON ch.id = a.chore_id)`,
		`(SELECT mp.id::text, 'meal_plan_created', CASE WHEN mp.kind = 'recipe' AND ` + recipeSharedWithGroup("r", "mp.group_id") + ` THEN r.title ELSE '' END, mp.created_at, COALESCE(mp.created_by, mp.cook_user_id), mp.group_id, 'meal_plan', mp.id::text, mp.slot, NULL::text, NULL::bigint, NULL::text, NULL::uuid, NULL::timestamptz
		FROM (
			SELECT id, group_id, recipe_id, kind, created_at, created_by, cook_user_id, slot
			FROM meal_plans
			WHERE group_id = $1` + upTo("created_at") + `
			ORDER BY created_at DESC, id
			LIMIT $2
		) mp
		LEFT JOIN recipes r ON r.id = mp.recipe_id)`,
		`(SELECT rcp.id::text, 'recipe_added', rcp.title, rcp.created_at, rcp.user_id, rcp.group_id, 'recipe', rcp.id::text, NULL::text, NULL::text, NULL::bigint, NULL::text, NULL::uuid, NULL::timestamptz
		FROM recipes rcp
		WHERE ` + recipeSharedWithGroup("rcp", "$1") + upTo("rcp.created_at") + `
		ORDER BY rcp.created_at DESC, rcp.id
		LIMIT $2)`,
		joined,
	}
	if q.Kinds.HouseholdOnly {
		// The household's own news only (plans/072 ripples).
		sources = []string{joined}
	}
	if q.Kinds.MemberLeft {
		// A removal is its own line (member_removed) for a reader who asks
		// for the household's changes.
		removals := ""
		if q.Kinds.Household {
			removals = " AND lm.removed_by IS NULL"
		}
		if q.Kinds.Household && q.Kinds.MemberMerge {
			// A merge is its own line (member_merged, D-83).
			removals += " AND lm.merged_into IS NULL"
		}
		sources = append(sources, `(SELECT 'left:' || lm.id::text, 'member_left', COALESCE(NULLIF(TRIM(lu.first_name), ''), ''), lm.left_at, lm.user_id, lm.group_id, 'member', lm.user_id::text, NULL::text, NULL::text, NULL::bigint, NULL::text, NULL::uuid, NULL::timestamptz
		FROM group_memberships lm
		JOIN users lu ON lu.id = lm.user_id
		WHERE lm.group_id = $1 AND lm.left_at IS NOT NULL`+removals+upTo("lm.left_at")+`
		ORDER BY lm.left_at DESC, lm.id
		LIMIT $2)`)
	}
	if q.Kinds.ExpenseDeleted {
		sources = append(sources, `(SELECT 'deleted:' || id::text, 'expense_deleted', description, deleted_at, deleted_by, group_id, 'expense', expense_id::text, NULL::text, NULL::text, amount, currency, NULL::uuid, NULL::timestamptz
		FROM expense_deletions
		WHERE group_id = $1`+upTo("deleted_at")+`
		ORDER BY deleted_at DESC, id
		LIMIT $2)`)
	}
	if q.Kinds.Settlements {
		// Settlements are few per household: the group index and a sort.
		// The answer is the counterparty's (the one who did not record it).
		sources = append(sources, `(SELECT s.id::text, 'settlement_sent', '', s.created_at, s.from_user_id, s.group_id, 'settlement', s.id::text, 'to', NULL::text, s.amount, sg.currency, s.to_user_id, NULL::timestamptz
		FROM settlements s
		JOIN groups sg ON sg.id = s.group_id
		WHERE s.group_id = $1`+upTo("s.created_at")+`
		ORDER BY s.created_at DESC, s.id
		LIMIT $2)`, `(SELECT 'answer:' || s.id::text,
		        CASE s.status WHEN 'confirmed' THEN 'settlement_confirmed' ELSE 'settlement_declined' END,
		        '', s.responded_at,
		        CASE WHEN s.created_by = s.from_user_id THEN s.to_user_id ELSE s.from_user_id END,
		        s.group_id, 'settlement', s.id::text,
		        CASE WHEN s.created_by = s.from_user_id THEN 'from' ELSE 'to' END,
		        NULL::text, s.amount, sg.currency,
		        CASE WHEN s.created_by = s.from_user_id THEN s.from_user_id ELSE s.to_user_id END,
		        NULL::timestamptz
		FROM settlements s
		JOIN groups sg ON sg.id = s.group_id
		WHERE s.group_id = $1 AND s.status IN ('confirmed', 'declined') AND s.responded_at IS NOT NULL`+upTo("s.responded_at")+`
		ORDER BY s.responded_at DESC, s.id
		LIMIT $2)`)
	}
	if q.Kinds.ListChecks {
		sources = append(sources, `(SELECT 'checked:' || ci.id::text, 'list_item_checked', ci.name, ci.checked_at, ci.checked_by, l.group_id, 'list', l.id::text, l.name, NULL::text, NULL::bigint, NULL::text, NULL::uuid, NULL::timestamptz
		FROM lists l
		CROSS JOIN LATERAL (
			SELECT id, name, checked_at, checked_by
			FROM list_items
			WHERE list_id = l.id AND checked_at IS NOT NULL`+upTo("checked_at")+`
			ORDER BY checked_at DESC, id
			LIMIT $2
		) ci
		WHERE l.group_id = $1
		ORDER BY ci.checked_at DESC, ci.id
		LIMIT $2)`)
	}
	if q.Kinds.ChoreTurns {
		sources = append(sources, `(SELECT tc.id::text, 'chore_' || tc.kind, tch.name, tc.changed_at, tc.changed_by, tc.group_id, 'chore', tc.chore_id::text, NULL::text, NULL::text, NULL::bigint, NULL::text,
		        CASE WHEN tc.kind = 'handed_on' THEN tc.assignee_after END,
		        CASE WHEN tc.kind = 'rescheduled' THEN tc.due_after END
		FROM (
			SELECT id, group_id, chore_id, kind, changed_by, assignee_after, due_after, changed_at
			FROM chore_turn_changes
			WHERE group_id = $1`+upTo("changed_at")+`
			ORDER BY changed_at DESC, id
			LIMIT $2
		) tc
		JOIN chores tch ON tch.id = tc.chore_id)`)
	}
	if q.Kinds.Household {
		// "That was me" lines only for an app that asks (D-83); an older one
		// would print their kind raw.
		mergeKinds := " AND kind NOT IN ('member_claimed', 'member_merged')"
		if q.Kinds.MemberMerge {
			mergeKinds = ""
		}
		// Time away only for an app that asks (plans/072).
		if !q.Kinds.Away {
			mergeKinds += " AND kind <> 'member_away'"
		}
		sources = append(sources, `(SELECT 'hc:' || hc.id::text, hc.kind,
		        CASE WHEN hc.target_user_id IS NOT NULL THEN COALESCE(NULLIF(TRIM(hu.first_name), ''), '') ELSE hc.title END,
		        hc.created_at, hc.actor_id, hc.group_id,
		        CASE hc.kind WHEN 'household_edited' THEN 'group' WHEN 'section_edited' THEN 'section' ELSE 'member' END,
		        COALESCE(hc.target_user_id::text, hc.group_id::text), hc.detail, NULL::text, NULL::bigint, NULL::text,
		        hc.target_user_id, (hc.due_on::timestamp AT TIME ZONE 'UTC')
		FROM (
			SELECT id, group_id, kind, actor_id, target_user_id, title, detail, due_on, created_at
			FROM household_changes
			WHERE group_id = $1`+mergeKinds+upTo("created_at")+`
			ORDER BY created_at DESC, id
			LIMIT $2
		) hc
		LEFT JOIN users hu ON hu.id = hc.target_user_id)`)
	}
	if q.Kinds.Pinwall {
		sources = append(sources, `(SELECT id::text, 'pinwall_post_created', LEFT(regexp_replace(btrim(content), '\s+', ' ', 'g'), 120), created_at, user_id, group_id, 'pinwall_post', id::text, NULL::text, NULL::text, NULL::bigint, NULL::text, NULL::uuid, NULL::timestamptz
		FROM pinwall_posts
		WHERE group_id = $1`+upTo("created_at")+`
		ORDER BY created_at DESC, id
		LIMIT $2)`)
	}

	query := `
		SELECT events.id, events.type, events.title, events.created_at, events.user_id, events.group_id,
		       events.entity_type, events.entity_id, events.context, events.change,
		       events.amount, events.currency, events.target_user_id, events.due_at,
		       NULLIF(TRIM(CONCAT(u.first_name, ' ', u.last_name)), '') AS user_name,
		       NULLIF(TRIM(CONCAT(tu.first_name, ' ', tu.last_name)), '') AS target_user_name
		FROM (
			` + strings.Join(sources, "\n\t\t\tUNION ALL\n\t\t\t") + `
		) events
		LEFT JOIN users u ON u.id = events.user_id
		LEFT JOIN users tu ON tu.id = events.target_user_id
		` + outer + `
		ORDER BY events.created_at DESC, events.type, events.id
		LIMIT $2
	`
	rows, err := r.pool.Query(ctx, query, args...)
	if err != nil {
		return nil, fmt.Errorf("list recent activity: %w", err)
	}
	defer rows.Close()

	var events []models.ActivityEvent
	for rows.Next() {
		var e models.ActivityEvent
		var userID *uuid.UUID
		var context, change, userName, currency *string
		if err := rows.Scan(&e.ID, &e.Type, &e.Title, &e.CreatedAt, &userID, &e.GroupID, &e.EntityType, &e.EntityId, &context, &change,
			&e.Amount, &currency, &e.TargetUserID, &e.DueAt, &userName, &e.TargetUserName); err != nil {
			return nil, fmt.Errorf("scan activity event: %w", err)
		}
		if change != nil {
			e.Change = &models.ExpenseChange{}
			if err := json.Unmarshal([]byte(*change), e.Change); err != nil {
				return nil, fmt.Errorf("decode activity change: %w", err)
			}
		}
		if currency != nil {
			e.Currency = *currency
		}
		e.UserID = userID
		e.Context = context
		e.UserName = userName
		events = append(events, e)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("activity rows error: %w", err)
	}
	return events, nil
}

// RecordChoreTurnChange keeps a chore turn skipped, rescheduled or handed on
// for the feed.
func (r *ActivityRepository) RecordChoreTurnChange(ctx context.Context, c models.ChoreTurnChange) error {
	_, err := r.pool.Exec(ctx, `
		INSERT INTO chore_turn_changes (group_id, chore_id, kind, changed_by, assignee_before, assignee_after, due_after)
		VALUES ($1, $2, $3, $4, $5, $6, $7)`,
		c.GroupID, c.ChoreID, c.Kind, c.ChangedBy, c.AssigneeBefore, c.AssigneeAfter, c.DueAfter)
	if err != nil {
		return fmt.Errorf("record chore turn change: %w", err)
	}
	return nil
}

// CountWeeklyActivity returns counts of household activity over the past 7 days.
func (r *ActivityRepository) CountWeeklyActivity(ctx context.Context, groupID uuid.UUID) (map[string]int, error) {
	cutoff := time.Now().UTC().AddDate(0, 0, -7)
	query := `
		SELECT
			(SELECT COUNT(*) FROM list_items li JOIN lists l ON l.id = li.list_id WHERE l.group_id = $1 AND li.created_at >= $2) AS lists,
			(SELECT COUNT(*) FROM expenses WHERE group_id = $1 AND created_at >= $2) AS expenses,
			(SELECT COUNT(*) FROM chore_completions WHERE group_id = $1 AND completed_at >= $2) AS chores,
			(SELECT COUNT(*) FROM meal_plans WHERE group_id = $1 AND created_at >= $2) AS meal_plans,
			(SELECT COUNT(*) FROM recipes rcp WHERE ` + recipeSharedWithGroup("rcp", "$1") + ` AND rcp.created_at >= $2) AS recipes
	`
	var lists, expenses, chores, mealPlans, recipes int
	if err := r.pool.QueryRow(ctx, query, groupID, cutoff).Scan(&lists, &expenses, &chores, &mealPlans, &recipes); err != nil {
		return nil, fmt.Errorf("count weekly activity: %w", err)
	}
	return map[string]int{
		"lists":      lists,
		"expenses":   expenses,
		"chores":     chores,
		"meal_plans": mealPlans,
		"recipes":    recipes,
	}, nil
}
