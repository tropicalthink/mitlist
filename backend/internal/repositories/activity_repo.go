package repositories

import (
	"context"
	"encoding/json"
	"fmt"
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

// ListRecentActivity returns the most recent household events across lists,
// expenses (made and edited), chores, meal plans, recipes, and members joining. The creator's
// own membership from the moment the household was made is not a "joined".
// An item deleted from its list is no longer news.
// A recipe is a household event only once it is shared with the household,
// so every member can open what the feed lists; a planned meal whose recipe
// is not shared with it carries no title, nor do leftovers and eating out
// (every app reads an untitled plan as "updated the meal plan").
//
// Each source contributes only its own newest `limit` rows, read from an
// index in that order, so the cost follows `limit`, not the household's
// history. Events at the same instant are ordered by type, then id.
func (r *ActivityRepository) ListRecentActivity(ctx context.Context, groupID uuid.UUID, limit int) ([]models.ActivityEvent, error) {
	if limit <= 0 {
		limit = 10
	}
	query := `
		SELECT events.id, events.type, events.title, events.created_at, events.user_id, events.group_id,
		       events.entity_type, events.entity_id, events.context, events.change,
		       NULLIF(TRIM(CONCAT(u.first_name, ' ', u.last_name)), '') AS user_name
		FROM (
			(SELECT li.id::text, 'list_item_added' as type, li.name as title, li.created_at, li.added_by as user_id, l.group_id, 'list' as entity_type, l.id::text as entity_id, l.name as context, NULL::text as change
			FROM lists l
			CROSS JOIN LATERAL (
				SELECT id, name, created_at, added_by
				FROM list_items
				WHERE list_id = l.id AND deleted_at IS NULL
				ORDER BY created_at DESC, id
				LIMIT $2
			) li
			WHERE l.group_id = $1
			ORDER BY li.created_at DESC, li.id
			LIMIT $2)
			UNION ALL
			(SELECT id::text, 'expense_created', description, created_at, payer_id, group_id, 'expense', id::text, NULL::text, NULL::text
			FROM expenses
			WHERE group_id = $1
			ORDER BY created_at DESC, id
			LIMIT $2)
			UNION ALL
			(SELECT ee.id::text, 'expense_edited', e.description, ee.edited_at, ee.edited_by, ee.group_id, 'expense', e.id::text, NULL::text,
			        json_build_object('changed', ee.changed, 'amount_before', ee.amount_before, 'amount_after', ee.amount_after,
			                          'currency', ee.currency_after,
			                          'currency_before', NULLIF(ee.currency_before, ee.currency_after))::text
			FROM (
				SELECT id, expense_id, group_id, edited_by, edited_at, changed, amount_before, amount_after, currency_before, currency_after
				FROM expense_edits
				WHERE group_id = $1
				ORDER BY edited_at DESC, id
				LIMIT $2
			) ee
			JOIN expenses e ON e.id = ee.expense_id)
			UNION ALL
			(SELECT c.id::text, 'chore_completed', ch.name, c.completed_at as created_at, c.completed_by as user_id, ch.group_id, 'chore', ch.id::text, NULL::text, NULL::text
			FROM (
				SELECT id, assignment_id, completed_at, completed_by
				FROM chore_completions
				WHERE group_id = $1
				ORDER BY completed_at DESC, id
				LIMIT $2
			) c
			JOIN chore_assignments a ON a.id = c.assignment_id
			JOIN chores ch ON ch.id = a.chore_id)
			UNION ALL
			(SELECT mp.id::text, 'meal_plan_created', CASE WHEN mp.kind = 'recipe' AND ` + recipeSharedWithGroup("r", "mp.group_id") + ` THEN r.title ELSE '' END, mp.created_at, mp.cook_user_id, mp.group_id, 'meal_plan', mp.id::text, mp.slot, NULL::text
			FROM (
				SELECT id, group_id, recipe_id, kind, created_at, cook_user_id, slot
				FROM meal_plans
				WHERE group_id = $1
				ORDER BY created_at DESC, id
				LIMIT $2
			) mp
			LEFT JOIN recipes r ON r.id = mp.recipe_id)
			UNION ALL
			(SELECT rcp.id::text, 'recipe_added', rcp.title, rcp.created_at, rcp.user_id, rcp.group_id, 'recipe', rcp.id::text, NULL::text, NULL::text
			FROM recipes rcp
			WHERE ` + recipeSharedWithGroup("rcp", "$1") + `
			ORDER BY rcp.created_at DESC, rcp.id
			LIMIT $2)
			UNION ALL
			(SELECT jm.id::text, 'member_joined', COALESCE(NULLIF(TRIM(ju.first_name), ''), ''), jm.joined_at, jm.user_id, jm.group_id, 'member', jm.user_id::text,
				CASE WHEN jm.first_joined_at IS NOT NULL THEN 'rejoined' END, NULL::text
			FROM group_memberships jm
			JOIN groups jg ON jg.id = jm.group_id
			JOIN users ju ON ju.id = jm.user_id
			WHERE jm.group_id = $1
			  AND NOT (jm.user_id = jg.created_by AND jm.joined_at <= jg.created_at + INTERVAL '1 minute')
			ORDER BY jm.joined_at DESC, jm.id
			LIMIT $2)
			UNION ALL
			(SELECT 'left:' || lm.id::text, 'member_left', COALESCE(NULLIF(TRIM(lu.first_name), ''), ''), lm.left_at, lm.user_id, lm.group_id, 'member', lm.user_id::text, NULL::text, NULL::text
			FROM group_memberships lm
			JOIN users lu ON lu.id = lm.user_id
			WHERE lm.group_id = $1 AND lm.left_at IS NOT NULL
			ORDER BY lm.left_at DESC, lm.id
			LIMIT $2)
		) events
		LEFT JOIN users u ON u.id = events.user_id
		ORDER BY events.created_at DESC, events.type, events.id
		LIMIT $2
	`
	rows, err := r.pool.Query(ctx, query, groupID, limit)
	if err != nil {
		return nil, fmt.Errorf("list recent activity: %w", err)
	}
	defer rows.Close()

	var events []models.ActivityEvent
	for rows.Next() {
		var e models.ActivityEvent
		var userID *uuid.UUID
		var context, change, userName *string
		if err := rows.Scan(&e.ID, &e.Type, &e.Title, &e.CreatedAt, &userID, &e.GroupID, &e.EntityType, &e.EntityId, &context, &change, &userName); err != nil {
			return nil, fmt.Errorf("scan activity event: %w", err)
		}
		if change != nil {
			e.Change = &models.ExpenseChange{}
			if err := json.Unmarshal([]byte(*change), e.Change); err != nil {
				return nil, fmt.Errorf("decode activity change: %w", err)
			}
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
