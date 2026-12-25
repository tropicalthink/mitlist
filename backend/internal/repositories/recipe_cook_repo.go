package repositories

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/models"
)

// RecipeCookRepo stores the household's cooked history (recipe_cooks).
type RecipeCookRepo struct {
	pool DBTX
}

// NewRecipeCookRepo creates a new RecipeCookRepo.
func NewRecipeCookRepo(pool DBTX) *RecipeCookRepo {
	return &RecipeCookRepo{pool: pool}
}

// ErrRecipeCookNotFound is returned when no cook has the asked id.
var ErrRecipeCookNotFound = errors.New("recipe cook not found")

const recipeCookColumns = `id, group_id, recipe_id, user_id, cooked_at, servings, meal_plan_id, created_at`

func scanRecipeCook(s recipeRowScanner) (models.RecipeCook, error) {
	var c models.RecipeCook
	err := s.Scan(&c.ID, &c.GroupID, &c.RecipeID, &c.UserID, &c.CookedAt, &c.Servings, &c.MealPlanID, &c.CreatedAt)
	return c, err
}

// RecordCook stores c unless a cook with its id, or of its planned meal,
// is already there; either way it returns the stored row, and whether
// this call wrote it.
func (r *RecipeCookRepo) RecordCook(ctx context.Context, c *models.RecipeCook) (*models.RecipeCook, bool, error) {
	row := r.pool.QueryRow(ctx, `
		INSERT INTO recipe_cooks (id, group_id, recipe_id, user_id, cooked_at, servings, meal_plan_id)
		VALUES ($1, $2, $3, $4, $5, $6, $7)
		ON CONFLICT DO NOTHING
		RETURNING `+recipeCookColumns, c.ID, c.GroupID, c.RecipeID, c.UserID, c.CookedAt, c.Servings, c.MealPlanID)
	stored, err := scanRecipeCook(row)
	if err == nil {
		return &stored, true, nil
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return nil, false, fmt.Errorf("record recipe cook: %w", err)
	}
	row = r.pool.QueryRow(ctx, `
		SELECT `+recipeCookColumns+`
		FROM recipe_cooks
		WHERE id = $1 OR ($2::uuid IS NOT NULL AND meal_plan_id = $2)
		ORDER BY (id = $1) DESC
		LIMIT 1`, c.ID, c.MealPlanID)
	stored, err = scanRecipeCook(row)
	if err != nil {
		return nil, false, fmt.Errorf("read existing recipe cook: %w", err)
	}
	return &stored, false, nil
}

// GetCook returns the cook with id, or ErrRecipeCookNotFound.
func (r *RecipeCookRepo) GetCook(ctx context.Context, id uuid.UUID) (*models.RecipeCook, error) {
	c, err := scanRecipeCook(r.pool.QueryRow(ctx, `SELECT `+recipeCookColumns+` FROM recipe_cooks WHERE id = $1`, id))
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, ErrRecipeCookNotFound
	}
	if err != nil {
		return nil, err
	}
	return &c, nil
}

// DeleteCook removes the cook with id; removing one already gone is fine.
func (r *RecipeCookRepo) DeleteCook(ctx context.Context, id uuid.UUID) error {
	_, err := r.pool.Exec(ctx, `DELETE FROM recipe_cooks WHERE id = $1`, id)
	return err
}

// ListCooks returns groupID's cooks since since, newest first, of the
// recipes userID may read: their own, the ones shared with groupID, or
// shared with them. Callers prove membership of groupID first.
func (r *RecipeCookRepo) ListCooks(ctx context.Context, userID, groupID uuid.UUID, since time.Time, limit int) ([]models.RecipeCook, error) {
	rows, err := r.pool.Query(ctx, `
		SELECT c.id, c.group_id, c.recipe_id, c.user_id, c.cooked_at, c.servings, c.meal_plan_id, c.created_at
		FROM recipe_cooks c
		JOIN recipes r ON r.id = c.recipe_id
		WHERE c.group_id = $1 AND c.cooked_at >= $2
		  AND (
			r.user_id = $3
			OR `+recipeSharedWithGroup("r", "$1")+`
			OR EXISTS (
				SELECT 1 FROM recipe_shares rs
				WHERE rs.recipe_id = r.id AND rs.shared_with_user_id = $3
			)
		  )
		ORDER BY c.cooked_at DESC, c.id
		LIMIT $4`, groupID, since, userID, limit)
	if err != nil {
		return nil, fmt.Errorf("list recipe cooks: %w", err)
	}
	defer rows.Close()
	out := make([]models.RecipeCook, 0)
	for rows.Next() {
		c, err := scanRecipeCook(rows)
		if err != nil {
			return nil, fmt.Errorf("scan recipe cook: %w", err)
		}
		out = append(out, c)
	}
	return out, rows.Err()
}

// CookStats answers how often and when last groupID cooked each recipe it
// ever cooked.
func (r *RecipeCookRepo) CookStats(ctx context.Context, groupID uuid.UUID) (map[uuid.UUID]models.RecipeCookStats, error) {
	return r.cookStats(ctx, "group_id = $1", groupID)
}

// CookStatsOfRecipe is CookStats of one recipe, for the household asked for or
// else the recipe's own.
func (r *RecipeCookRepo) CookStatsOfRecipe(ctx context.Context, recipeID uuid.UUID, asked *uuid.UUID) (models.RecipeCookStats, error) {
	stats, err := r.cookStats(ctx, "recipe_id = $1 AND group_id = COALESCE($2, (SELECT group_id FROM recipes WHERE id = $1))", recipeID, asked)
	return stats[recipeID], err
}

func (r *RecipeCookRepo) cookStats(ctx context.Context, which string, args ...any) (map[uuid.UUID]models.RecipeCookStats, error) {
	out := make(map[uuid.UUID]models.RecipeCookStats)
	rows, err := r.pool.Query(ctx, `
		SELECT recipe_id, COUNT(*), MAX(cooked_at)
		FROM recipe_cooks
		WHERE `+which+`
		GROUP BY recipe_id`, args...)
	if err != nil {
		return nil, fmt.Errorf("recipe cook stats: %w", err)
	}
	defer rows.Close()
	for rows.Next() {
		var id uuid.UUID
		var s models.RecipeCookStats
		if err := rows.Scan(&id, &s.Count, &s.LastCookedAt); err != nil {
			return nil, fmt.Errorf("scan recipe cook stats: %w", err)
		}
		out[id] = s
	}
	return out, rows.Err()
}
