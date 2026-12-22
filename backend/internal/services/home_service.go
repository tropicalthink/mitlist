package services

import (
	"context"
	"sync"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/safego"
)

type homeGroupReader interface {
	GetGroup(context.Context, uuid.UUID, uuid.UUID) (*models.Group, error)
}

type homeActivityReader interface {
	readActivityForMember(context.Context, uuid.UUID, ActivityRead) (ActivityPage, error)
}

type homePinwallReader interface {
	listPostsForMember(context.Context, *models.User, uuid.UUID, int, int) ([]models.PinwallPost, error)
}

type homeMealPlanReader interface {
	listMealPlansForMember(context.Context, uuid.UUID, time.Time, time.Time) ([]models.MealPlan, error)
}

type homeRecipeReader interface {
	getRecipesForMember(context.Context, uuid.UUID, uuid.UUID, []uuid.UUID) (map[uuid.UUID]*models.Recipe, error)
}

// HomeService builds the data needed for the initial household screen in one
// authenticated request. GroupService proves membership once; package-private
// feature reads then reuse that proof while preserving their other rules.
type HomeService struct {
	groups    homeGroupReader
	activity  homeActivityReader
	pinwall   homePinwallReader
	mealPlans homeMealPlanReader
	recipes   homeRecipeReader
}

func NewHomeService(
	groups homeGroupReader,
	activity homeActivityReader,
	pinwall homePinwallReader,
	mealPlans homeMealPlanReader,
	recipes homeRecipeReader,
) *HomeService {
	return &HomeService{
		groups: groups, activity: activity, pinwall: pinwall,
		mealPlans: mealPlans, recipes: recipes,
	}
}

// GetSnapshot returns the household plus best-effort Home sections. A missing
// or unauthorized household fails the request; optional sections fail
// independently and leave the client's previously cached data intact.
// [activity] is what the reader asked of the feed (GET /home's include=):
// apps print an unknown type as it is, so the newer kinds go only to those
// that ask.
func (s *HomeService) GetSnapshot(
	ctx context.Context,
	user *models.User,
	groupID uuid.UUID,
	date time.Time,
	activity models.ActivityIncludes,
) (*models.HomeSnapshot, error) {
	group, err := s.groups.GetGroup(ctx, user.ID, groupID)
	if err != nil {
		return nil, err
	}

	snapshot := &models.HomeSnapshot{
		Group:        group,
		Activities:   make([]models.ActivityEvent, 0),
		PinwallPosts: make([]models.PinwallPost, 0),
		TodayMeals:   make([]models.HomeMeal, 0),
	}

	var wg sync.WaitGroup
	// Each section fails alone, a panic included: outside the request's own
	// goroutine one would take the server down.
	section := func(name string, failed *bool, read func()) {
		wg.Go(func() {
			if err := safego.Run(name, read); err != nil {
				*failed = true
			}
		})
	}
	section("home activity", &snapshot.ActivityError, func() {
		page, sectionErr := s.activity.readActivityForMember(ctx, groupID, ActivityRead{Limit: 10, Include: activity})
		if sectionErr != nil {
			snapshot.ActivityError = true
			return
		}
		snapshot.Activities = page.Events
	})
	section("home pinwall", &snapshot.PinwallError, func() {
		posts, sectionErr := s.pinwall.listPostsForMember(ctx, user, groupID, 50, 0)
		if sectionErr != nil {
			snapshot.PinwallError = true
			return
		}
		snapshot.PinwallPosts = posts
	})
	section("home meals", &snapshot.TodayMealError, func() {
		plans, sectionErr := s.mealPlans.listMealPlansForMember(ctx, groupID, date, date)
		if sectionErr != nil {
			snapshot.TodayMealError = true
			return
		}
		recipeIDs := make([]uuid.UUID, 0, len(plans))
		seenRecipes := make(map[uuid.UUID]struct{}, len(plans))
		for i := range plans {
			id := plans[i].RecipeID
			if id == nil {
				continue
			}
			if _, seen := seenRecipes[*id]; seen {
				continue
			}
			seenRecipes[*id] = struct{}{}
			recipeIDs = append(recipeIDs, *id)
		}
		recipes, recipeErr := s.recipes.getRecipesForMember(ctx, user.ID, groupID, recipeIDs)
		if recipeErr != nil {
			recipes = nil
		}
		meals := make([]models.HomeMeal, len(plans))
		for i := range plans {
			meals[i].Plan = plans[i]
			if id := plans[i].RecipeID; id != nil {
				meals[i].Recipe = recipes[*id]
			}
		}
		snapshot.TodayMeals = meals
	})
	wg.Wait()

	return snapshot, nil
}
