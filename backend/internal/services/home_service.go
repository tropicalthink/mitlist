package services

import (
	"context"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/safego"
	"github.com/mitlist-app/mitlist/internal/trip"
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
	recipesOfMealsForMember(ctx context.Context, userID, groupID uuid.UUID, from, to time.Time) (map[uuid.UUID]*models.Recipe, error)
}

// HomeService builds the data needed for the initial household screen in one
// authenticated request. GroupService proves membership once, beside the
// package-private feature reads: what they read is given out only with that
// proof, and they keep their other rules.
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
	snapshot := &models.HomeSnapshot{
		Activities:   make([]models.ActivityEvent, 0),
		PinwallPosts: make([]models.PinwallPost, 0),
		TodayMeals:   make([]models.HomeMeal, 0),
	}

	reads := []func(context.Context) error{func(ctx context.Context) (err error) {
		snapshot.Group, err = s.groups.GetGroup(ctx, user.ID, groupID)
		return err
	}}
	// Each section fails alone, a panic included.
	section := func(name string, failed *bool, read func(context.Context) error) {
		reads = append(reads, func(ctx context.Context) error {
			var err error
			if panicked := safego.Run(name, func() { err = read(ctx) }); panicked != nil || err != nil {
				*failed = true
			}
			return nil
		})
	}
	section("home activity", &snapshot.ActivityError, func(ctx context.Context) error {
		page, err := s.activity.readActivityForMember(ctx, groupID, ActivityRead{Limit: 10, Include: activity})
		if err == nil {
			snapshot.Activities = page.Events
		}
		return err
	})
	section("home pinwall", &snapshot.PinwallError, func(ctx context.Context) error {
		posts, err := s.pinwall.listPostsForMember(ctx, user, groupID, 50, 0)
		if err == nil {
			snapshot.PinwallPosts = posts
		}
		return err
	})
	section("home meals", &snapshot.TodayMealError, func(ctx context.Context) error {
		var plans []models.MealPlan
		var recipes map[uuid.UUID]*models.Recipe
		err := trip.Together(ctx, func(ctx context.Context) (err error) {
			plans, err = s.mealPlans.listMealPlansForMember(ctx, groupID, date, date)
			return err
		}, func(ctx context.Context) error {
			// Without their recipes the meals still show.
			recipes, _ = s.recipes.recipesOfMealsForMember(ctx, user.ID, groupID, date, date)
			return nil
		})
		if err != nil {
			return err
		}
		meals := make([]models.HomeMeal, len(plans))
		for i := range plans {
			meals[i].Plan = plans[i]
			if id := plans[i].RecipeID; id != nil {
				meals[i].Recipe = recipes[*id]
			}
		}
		snapshot.TodayMeals = meals
		return nil
	})
	if err := trip.Together(ctx, reads...); err != nil {
		return nil, err
	}
	return snapshot, nil
}
