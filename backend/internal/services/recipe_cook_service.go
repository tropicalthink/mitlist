package services

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// RecipeCookStore is the cooked history's storage.
type RecipeCookStore interface {
	RecordCook(ctx context.Context, c *models.RecipeCook) (*models.RecipeCook, bool, error)
	GetCook(ctx context.Context, id uuid.UUID) (*models.RecipeCook, error)
	DeleteCook(ctx context.Context, id uuid.UUID) error
	ListCooks(ctx context.Context, userID, groupID uuid.UUID, since time.Time, limit int) ([]models.RecipeCook, error)
	CookStats(ctx context.Context, groupID uuid.UUID) (map[uuid.UUID]models.RecipeCookStats, error)
	CookStatsOfRecipe(ctx context.Context, recipeID uuid.UUID, asked *uuid.UUID) (models.RecipeCookStats, error)
}

// MealPlanLookup reads one planned meal.
type MealPlanLookup interface {
	GetMealPlanByID(ctx context.Context, id uuid.UUID) (*models.MealPlan, error)
}

// RecipeCookService records what a household cooked and answers how often
// (plans/064, D-57). A cook is the household's: any member who can open
// the recipe records, reads and undoes it. A private recipe's cooks are
// seen only by those who can open the recipe.
type RecipeCookService struct {
	cooks   RecipeCookStore
	recipes *RecipeService
	groups  GroupMembershipChecker
	meals   MealPlanLookup
}

// NewRecipeCookService creates a new RecipeCookService.
func NewRecipeCookService(cooks RecipeCookStore, recipes *RecipeService, groups GroupMembershipChecker, meals MealPlanLookup) *RecipeCookService {
	return &RecipeCookService{cooks: cooks, recipes: recipes, groups: groups, meals: meals}
}

const (
	maxCookServings = 1000
	// cookListLimit caps one read of the history: a year of two cooked
	// meals a day fits with room.
	cookListLimit = 2000
)

// cookListWindow is how far back GET /recipes/cooks reads by default.
const cookListWindow = 365 * 24 * time.Hour

// RecordCook is what the app sends for one cook.
type RecordCook struct {
	ID         uuid.UUID
	GroupID    uuid.UUID
	CookedAt   *time.Time
	Servings   *int
	MealPlanID *uuid.UUID
}

// cookHousehold proves userID may record or read groupID's cooks.
func (s *RecipeCookService) cookHousehold(ctx context.Context, userID, groupID uuid.UUID) error {
	if repositories.OutsideGroupScope(ctx, &groupID) {
		return &api.PermissionDeniedError{Action: "record cooks"}
	}
	return requireGroupMember(ctx, s.groups, groupID, userID)
}

// Record stores one cook of recipeID. The same id sent again, or a second
// cook of a planned meal already cooked, answers the cook already stored
// and false.
func (s *RecipeCookService) Record(ctx context.Context, userID, recipeID uuid.UUID, in RecordCook) (*models.RecipeCook, bool, error) {
	if in.ID == uuid.Nil {
		in.ID = uuid.New()
	}
	if in.GroupID == uuid.Nil {
		return nil, false, &api.ValidationError{Field: "group_id", Message: "is required"}
	}
	now := time.Now().UTC()
	cookedAt := now
	if in.CookedAt != nil {
		cookedAt = in.CookedAt.UTC()
		if cookedAt.After(now.Add(24*time.Hour)) || cookedAt.Year() < 2000 {
			return nil, false, &api.ValidationError{Field: "cooked_at", Message: "must be a time up to a day from now"}
		}
	}
	if in.Servings != nil && (*in.Servings < 1 || *in.Servings > maxCookServings) {
		return nil, false, &api.ValidationError{Field: "servings", Message: "must be between 1 and 1000"}
	}
	if err := s.cookHousehold(ctx, userID, in.GroupID); err != nil {
		return nil, false, err
	}
	recipe, err := s.recipes.GetRecipe(ctx, userID, recipeID)
	if err != nil {
		return nil, false, err
	}
	mealPlanID := in.MealPlanID
	if mealPlanID != nil {
		// A meal the server does not know in this household (one planned
		// offline whose create has not synced) is not linked; the cook
		// still counts.
		meal, err := s.meals.GetMealPlanByID(ctx, *mealPlanID)
		if err != nil || meal.GroupID != in.GroupID {
			mealPlanID = nil
		}
	}
	user := userID
	stored, inserted, err := s.cooks.RecordCook(ctx, &models.RecipeCook{
		ID:         in.ID,
		GroupID:    in.GroupID,
		RecipeID:   recipeID,
		UserID:     &user,
		CookedAt:   cookedAt,
		Servings:   in.Servings,
		MealPlanID: mealPlanID,
	})
	if err != nil {
		return nil, false, err
	}
	if !inserted && (stored.GroupID != in.GroupID || stored.RecipeID != recipeID) {
		return nil, false, &api.ConflictError{Resource: "cook"}
	}
	if inserted {
		s.recipes.publishRecipe("recipe:cooked", recipe)
	}
	return stored, inserted, nil
}

// Undo removes one cook of recipeID. A cook already gone answers not found.
func (s *RecipeCookService) Undo(ctx context.Context, userID, recipeID, cookID uuid.UUID) error {
	cook, err := s.cooks.GetCook(ctx, cookID)
	if errors.Is(err, repositories.ErrRecipeCookNotFound) {
		return api.ErrNotFound
	}
	if err != nil {
		return err
	}
	if cook.RecipeID != recipeID {
		return api.ErrNotFound
	}
	if err := s.cookHousehold(ctx, userID, cook.GroupID); err != nil {
		if errors.Is(err, api.ErrPermissionDenied) {
			return api.ErrNotFound
		}
		return err
	}
	recipe, err := s.recipes.GetRecipe(ctx, userID, recipeID)
	if err != nil {
		if errors.Is(err, api.ErrPermissionDenied) {
			return api.ErrNotFound
		}
		return err
	}
	if err := s.cooks.DeleteCook(ctx, cookID); err != nil {
		return err
	}
	// The same event: how often it was cooked changed.
	s.recipes.publishRecipe("recipe:cooked", recipe)
	return nil
}

// List returns groupID's cooks since since (a year back when nil), newest
// first, of the recipes userID can open.
func (s *RecipeCookService) List(ctx context.Context, userID, groupID uuid.UUID, since *time.Time) ([]models.RecipeCook, error) {
	if err := s.cookHousehold(ctx, userID, groupID); err != nil {
		return nil, err
	}
	from := time.Now().UTC().Add(-cookListWindow)
	if since != nil {
		from = since.UTC()
	}
	return s.cooks.ListCooks(ctx, userID, groupID, from, cookListLimit)
}

// AddStats runs read, which proves the reader may read groupID and answers
// recipes, and fills in each one's cook_count and last_cooked_at there.
func (s *RecipeCookService) AddStats(ctx context.Context, groupID uuid.UUID, read func(context.Context) ([]models.Recipe, error)) ([]models.Recipe, error) {
	var recipes []models.Recipe
	var stats map[uuid.UUID]models.RecipeCookStats
	err := trip.Together(ctx, func(ctx context.Context) (err error) {
		recipes, err = read(ctx)
		return err
	}, func(ctx context.Context) (err error) {
		stats, err = s.cooks.CookStats(ctx, groupID)
		return err
	})
	if err != nil {
		return nil, err
	}
	for i := range recipes {
		setCookStats(&recipes[i], stats[recipes[i].ID])
	}
	return recipes, nil
}

// AddRecipeStats is AddStats of one recipe, which read proves userID may open.
func (s *RecipeCookService) AddRecipeStats(ctx context.Context, userID, recipeID uuid.UUID, asked *uuid.UUID, read func(context.Context) (*models.Recipe, error)) (*models.Recipe, error) {
	var recipe *models.Recipe
	var household *uuid.UUID
	var stats models.RecipeCookStats
	err := trip.Together(ctx, func(ctx context.Context) (err error) {
		if recipe, err = read(ctx); err != nil {
			return err
		}
		household, err = s.statsHousehold(ctx, userID, asked, recipe)
		return err
	}, func(ctx context.Context) (err error) {
		stats, err = s.cooks.CookStatsOfRecipe(ctx, recipeID, asked)
		return err
	})
	if err != nil || household == nil {
		return recipe, err
	}
	counted := *recipe
	setCookStats(&counted, stats)
	return &counted, nil
}

func setCookStats(recipe *models.Recipe, stats models.RecipeCookStats) {
	recipe.CookCount = &stats.Count
	if stats.Count > 0 {
		last := stats.LastCookedAt.UTC()
		recipe.LastCookedAt = &last
	}
}

// statsHousehold is the household a single recipe read counts cooks for:
// the one asked for, which userID must belong to, else the household the
// recipe is shared with when userID belongs to it, else none.
func (s *RecipeCookService) statsHousehold(ctx context.Context, userID uuid.UUID, asked *uuid.UUID, recipe *models.Recipe) (*uuid.UUID, error) {
	if asked != nil {
		if err := s.cookHousehold(ctx, userID, *asked); err != nil {
			return nil, err
		}
		return asked, nil
	}
	if !recipe.SharedWithHousehold() {
		return nil, nil
	}
	if err := s.cookHousehold(ctx, userID, *recipe.GroupID); err != nil {
		if errors.Is(err, api.ErrPermissionDenied) {
			return nil, nil
		}
		return nil, err
	}
	return recipe.GroupID, nil
}
