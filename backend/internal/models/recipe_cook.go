package models

import (
	"time"

	"github.com/google/uuid"
)

// RecipeCook is one time a household cooked a recipe (plans/064, D-57).
// ID is chosen by the app, so a replayed record lands on the same row.
type RecipeCook struct {
	ID       uuid.UUID `json:"id"`
	GroupID  uuid.UUID `json:"group_id"`
	RecipeID uuid.UUID `json:"recipe_id"`
	// UserID is who cooked; nil once that account is gone.
	UserID   *uuid.UUID `json:"user_id,omitempty"`
	CookedAt time.Time  `json:"cooked_at"`
	// Servings cooked, nil when not said.
	Servings *int `json:"servings,omitempty"`
	// MealPlanID is the planned meal this cook was, if any. A planned meal
	// is cooked at most once.
	MealPlanID *uuid.UUID `json:"meal_plan_id,omitempty"`
	CreatedAt  time.Time  `json:"created_at"`
}

// RecipeCookStats is how often one household cooked one recipe.
type RecipeCookStats struct {
	Count        int
	LastCookedAt time.Time
}
