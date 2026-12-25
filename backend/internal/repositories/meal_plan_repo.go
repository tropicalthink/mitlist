package repositories

import (
	"context"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// MealPlanRepo handles raw SQL operations for meal plans.
type MealPlanRepo struct {
	pool DBTX
}

// NewMealPlanRepo creates a new MealPlanRepo.
func NewMealPlanRepo(pool DBTX) *MealPlanRepo {
	return &MealPlanRepo{pool: pool}
}

// cookLivingHere is `user` while they live in household `group`, held there
// until the write is done, else nobody: leaving takes a person off the dinners
// they were to cook, and one planned at that moment would keep them. The
// household is held first, as leaving does, so the two never wait for each
// other.
func cookLivingHere(group, user string) string {
	return `(SELECT gm.user_id FROM groups g JOIN group_memberships gm ON gm.group_id = g.id
		WHERE g.id = ` + group + ` AND gm.user_id = ` + user + ` AND gm.left_at IS NULL
		FOR KEY SHARE OF g FOR SHARE OF gm)`
}

// CreateMealPlan inserts a new meal plan.
func (r *MealPlanRepo) CreateMealPlan(ctx context.Context, mp *models.MealPlan) error {
	return insertingMealPlan(mp).Run(ctx, r.pool)
}

// CreateMealPlanAhead is CreateMealPlan for by, together with what has to hold
// for it (see ahead): by and the cook live there, and the recipe is one by may
// read.
func (r *MealPlanRepo) CreateMealPlanAhead(ctx context.Context, by uuid.UUID, mp *models.MealPlan) error {
	people := []uuid.UUID{by}
	if mp.CookUserID != nil {
		people = append(people, *mp.CookUserID)
	}
	return ahead(ctx, r.pool, liveIn(mp.GroupID, people...),
		trip.Check(trip.ErrWaits, mayPlan("$3::uuid", "$1::uuid", "$2::uuid"), by, mp.GroupID, mp.RecipeID), insertingMealPlan(mp))
}

// mayPlan is whether user may read recipe, by what they know in group; true
// for no recipe.
func mayPlan(recipe, user, group string) string {
	return `(` + recipe + ` IS NULL OR EXISTS (SELECT 1 FROM recipes r WHERE r.id = ` + recipe + ` AND ` + readableRecipe(user, group) + `))`
}

const mealPlanColumns = `id, group_id, date, slot, kind, recipe_id, note, servings, cook_user_id, created_at, updated_at`

// UpdateMealPlanAhead makes patch for by, who lives with the meal (see ahead).
func (r *MealPlanRepo) UpdateMealPlanAhead(ctx context.Context, by, id uuid.UUID, patch models.MealPlanPatch) (*models.MealPlan, error) {
	if patch.Kind == nil && patch.RecipeID != nil {
		return nil, trip.ErrWaits // whether it fits depends on the meal
	}
	return r.mealAhead(ctx, `
		UPDATE meal_plans SET
			date = COALESCE($3, date), slot = COALESCE($4, slot), servings = COALESCE($5, servings), cook_user_id = COALESCE($6, cook_user_id),
			kind = COALESCE($7, kind), recipe_id = CASE WHEN $7::text IS NULL THEN recipe_id ELSE $8::uuid END,
			note = CASE WHEN $7::text IS NULL AND $9::text IS NULL THEN note ELSE NULLIF($9, '') END, updated_at = NOW()
		WHERE id = $1 AND `+livesIn("$2", "meal_plans.group_id")+` AND ($6::uuid IS NULL OR `+livesIn("$6", "meal_plans.group_id")+`)
			AND (recipe_id = $8 OR `+mayPlan("$8::uuid", "$2", "meal_plans.group_id")+`)`,
		id, by, patch.Date, patch.Slot, patch.Servings, patch.CookUserID, patch.Kind, patch.RecipeID, patch.Note)
}

// DeleteMealPlanAhead deletes a meal for by, who lives with it, and answers
// what it was (see ahead).
func (r *MealPlanRepo) DeleteMealPlanAhead(ctx context.Context, by, id uuid.UUID) (*models.MealPlan, error) {
	return r.mealAhead(ctx, `DELETE FROM meal_plans WHERE id = $1 AND `+livesIn("$2", "meal_plans.group_id"), id, by)
}

func (r *MealPlanRepo) mealAhead(ctx context.Context, change string, args ...any) (mp *models.MealPlan, err error) {
	return mp, ahead(ctx, r.pool, trip.Exactly(trip.ErrWaits, 1, func(rows pgx.Rows) (err error) {
		mp, err = pgx.CollectOneRow(rows, func(row pgx.CollectableRow) (*models.MealPlan, error) { return scanMealPlan(row) })
		return err
	}, change+` RETURNING `+mealPlanColumns, args...))
}

func insertingMealPlan(mp *models.MealPlan) trip.Statement {
	if mp.ID == uuid.Nil {
		mp.ID = uuid.New()
	}
	if mp.Kind == "" {
		mp.Kind = models.MealKindRecipe
	}
	now := time.Now().UTC()
	mp.CreatedAt = now
	mp.UpdatedAt = now

	return trip.Statement{SQL: `
		INSERT INTO meal_plans (id, group_id, date, slot, kind, recipe_id, note, servings, cook_user_id, created_by, created_at, updated_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, ` + cookLivingHere("$2", "$9") + `, $10, $11, $12)
	`, Args: []any{mp.ID, mp.GroupID, mp.Date, mp.Slot, mp.Kind, mp.RecipeID, mp.Note, mp.Servings, mp.CookUserID, mp.CreatedBy, mp.CreatedAt, mp.UpdatedAt}}
}

// GetMealPlanByID retrieves a meal plan by its ID.
func (r *MealPlanRepo) GetMealPlanByID(ctx context.Context, id uuid.UUID) (*models.MealPlan, error) {
	row := r.pool.QueryRow(ctx, `
		SELECT `+mealPlanColumns+`
		FROM meal_plans
		WHERE id = $1
	`, id)

	mp, err := scanMealPlan(row)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, notFound("meal plan")
		}
		return nil, err
	}
	return mp, nil
}

// scanMealPlan reads one row of the meal_plans columns in table order.
func scanMealPlan(row pgx.Row) (*models.MealPlan, error) {
	var mp models.MealPlan
	if err := row.Scan(&mp.ID, &mp.GroupID, &mp.Date, &mp.Slot, &mp.Kind, &mp.RecipeID, &mp.Note, &mp.Servings, &mp.CookUserID, &mp.CreatedAt, &mp.UpdatedAt); err != nil {
		return nil, err
	}
	return &mp, nil
}

// ListMealPlansByGroup returns meal plans for a group within a date range.
func (r *MealPlanRepo) ListMealPlansByGroup(ctx context.Context, groupID uuid.UUID, from, to time.Time) ([]models.MealPlan, error) {
	rows, err := r.pool.Query(ctx, `
		SELECT `+mealPlanColumns+`
		FROM meal_plans
		WHERE group_id = $1 AND date >= $2 AND date <= $3
		ORDER BY date ASC, slot ASC
	`, groupID, from, to)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var plans []models.MealPlan
	for rows.Next() {
		mp, err := scanMealPlan(rows)
		if err != nil {
			return nil, err
		}
		plans = append(plans, *mp)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	return plans, nil
}

// UpdateMealPlan updates an existing meal plan.
func (r *MealPlanRepo) UpdateMealPlan(ctx context.Context, mp *models.MealPlan) error {
	mp.UpdatedAt = time.Now().UTC()
	cmd, err := r.pool.Exec(ctx, `
		UPDATE meal_plans
		SET date = $1, slot = $2, kind = $3, recipe_id = $4, note = $5, servings = $6, cook_user_id = `+cookLivingHere("meal_plans.group_id", "$7")+`, updated_at = $8
		WHERE id = $9
	`, mp.Date, mp.Slot, mp.Kind, mp.RecipeID, mp.Note, mp.Servings, mp.CookUserID, mp.UpdatedAt, mp.ID)
	if err != nil {
		return err
	}
	if cmd.RowsAffected() == 0 {
		return notFound("meal plan")
	}
	return nil
}

// DeleteMealPlan removes a meal plan by ID.
func (r *MealPlanRepo) DeleteMealPlan(ctx context.Context, id uuid.UUID) error {
	cmd, err := r.pool.Exec(ctx, `DELETE FROM meal_plans WHERE id = $1`, id)
	if err != nil {
		return err
	}
	if cmd.RowsAffected() == 0 {
		return notFound("meal plan")
	}
	return nil
}
