package services

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/mock"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories/mocks"
)

// While the database was away these said "not found", "not yours" or "wrong
// code": a phone drops a refused change for good, and a person throws away a
// code that still works.
func TestALookUpThatFailedIsNoRefusal(t *testing.T) {
	ctx := context.Background()
	today := time.Date(2027, 3, 1, 0, 0, 0, 0, time.UTC)
	user, home, list, recipe := uuid.New(), uuid.New(), uuid.New(), uuid.New()
	for name, try := range map[string]func(err error) error{
		"a guest": func(err error) error {
			users := new(mocks.MockUserRepo)
			users.On("GetByID", ctx, user).Return(nil, err)
			_, got := NewGuestService(users, nil, nil).GetGuest(ctx, user)
			return got
		},
		"an emailed code": func(err error) error {
			auth := new(mocks.MockAuthRepo)
			auth.On("ConsumeEmailVerification", ctx, resetTokenHash("code"), uuid.Nil).Return(uuid.Nil, err)
			_, got := NewUserService(nil, auth, nil, nil).VerifyEmail(ctx, "code", "")
			return got
		},
		"the list dinners go on": func(err error) error {
			meals, recipes, lists, groups := new(mocks.MockMealPlanRepo), new(mocks.MockRecipeRepo), new(mocks.MockListRepo), new(mocks.MockGroupRepo)
			groups.On("GetMembership", mock.Anything, home, user).Return(&models.GroupMembership{Role: "member"}, nil)
			meals.On("ListMealPlansByGroup", mock.Anything, home, mock.Anything, mock.Anything).Return([]models.MealPlan{{ID: uuid.New(), GroupID: home, Kind: models.MealKindRecipe, RecipeID: &recipe}}, nil)
			recipes.On("GetReadableRecipesOfMeals", mock.Anything, user, home, mock.Anything, mock.Anything).Return(map[uuid.UUID]*models.Recipe{recipe: {ID: recipe, UserID: user}}, nil)
			lists.On("ListItemsByList", mock.Anything, list, mock.Anything, mock.Anything).Return(nil, nil)
			recipes.On("ListIngredientsOfMeals", mock.Anything, home, mock.Anything, mock.Anything).Return(map[uuid.UUID][]models.RecipeIngredient{recipe: {{Name: "Milk"}}}, nil)
			lists.On("GetListByID", mock.Anything, list).Return(nil, err)
			_, _, got := NewMealPlanService(meals, groups, recipes, lists).GenerateShoppingList(ctx, &models.User{ID: user}, home, today, today.AddDate(0, 0, 1), &list)
			return got
		},
	} {
		assert.Equal(t, 503, api.HTTPStatusForError(try(context.DeadlineExceeded)), name)
		assert.Less(t, api.HTTPStatusForError(try(pgx.ErrNoRows)), 500, name)
	}
}
