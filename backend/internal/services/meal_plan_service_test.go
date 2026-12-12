package services

import (
	"context"
	"fmt"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories/mocks"
)

func newMealPlanService(mpRepo *mocks.MockMealPlanRepo, groupRepo *mocks.MockGroupRepo, recipeRepo *mocks.MockRecipeRepo, listRepo *mocks.MockListRepo) *MealPlanService {
	if recipeRepo == nil {
		// A recipe every caller may plan with. Since 000058 there is no
		// server-wide public flag to express that, so grant an explicit share
		// instead — the third arm of the same access rule.
		recipeRepo = new(mocks.MockRecipeRepo)
		recipeRepo.On("GetRecipeByID", mock.Anything, mock.Anything).Return(&models.Recipe{UserID: uuid.Nil}, nil).Maybe()
		recipeRepo.On("GetRecipeShareByUser", mock.Anything, mock.Anything, mock.Anything).Return(&models.RecipeShare{}, nil).Maybe()
	}
	return NewMealPlanService(mpRepo, groupRepo, recipeRepo, listRepo)
}

func TestMealPlanService_CreateMealPlan(t *testing.T) {
	ctx := context.Background()
	groupID := uuid.New()
	userID := uuid.New()
	recipeID := uuid.New()
	user := &models.User{ID: userID}

	t.Run("success with defaults", func(t *testing.T) {
		mpRepo := new(mocks.MockMealPlanRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := newMealPlanService(mpRepo, groupRepo, nil, nil)

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		mpRepo.On("CreateMealPlan", ctx, mock.AnythingOfType("*models.MealPlan")).Return(nil)

		mp := &models.MealPlan{
			GroupID:  groupID,
			RecipeID: &recipeID,
			Date:     time.Now(),
		}
		err := svc.CreateMealPlan(ctx, user, mp)
		require.NoError(t, err)
		// Default slot and servings are applied.
		assert.Equal(t, "dinner", mp.Slot)
		assert.Equal(t, 1, mp.Servings)
	})

	t.Run("non-member is denied", func(t *testing.T) {
		mpRepo := new(mocks.MockMealPlanRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := newMealPlanService(mpRepo, groupRepo, nil, nil)

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(nil, pgx.ErrNoRows)

		mp := &models.MealPlan{GroupID: groupID, RecipeID: &recipeID, Date: time.Now()}
		err := svc.CreateMealPlan(ctx, user, mp)
		require.Error(t, err)
		var pe *api.PermissionDeniedError
		assert.ErrorAs(t, err, &pe)
	})

	t.Run("explicit slot and servings are preserved", func(t *testing.T) {
		mpRepo := new(mocks.MockMealPlanRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := newMealPlanService(mpRepo, groupRepo, nil, nil)

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		mpRepo.On("CreateMealPlan", ctx, mock.AnythingOfType("*models.MealPlan")).Return(nil)

		mp := &models.MealPlan{GroupID: groupID, RecipeID: &recipeID, Date: time.Now(), Slot: "lunch", Servings: 4}
		err := svc.CreateMealPlan(ctx, user, mp)
		require.NoError(t, err)
		assert.Equal(t, "lunch", mp.Slot)
		assert.Equal(t, 4, mp.Servings)
	})
}

func TestMealPlanService_GetMealPlan(t *testing.T) {
	ctx := context.Background()
	groupID := uuid.New()
	userID := uuid.New()
	mpID := uuid.New()
	user := &models.User{ID: userID}

	t.Run("success", func(t *testing.T) {
		mpRepo := new(mocks.MockMealPlanRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := newMealPlanService(mpRepo, groupRepo, nil, nil)

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		mpRepo.On("GetMealPlanByID", ctx, mpID).Return(&models.MealPlan{ID: mpID, GroupID: groupID}, nil)

		mp, err := svc.GetMealPlan(ctx, user, mpID)
		require.NoError(t, err)
		assert.Equal(t, mpID, mp.ID)
	})

	t.Run("not found", func(t *testing.T) {
		mpRepo := new(mocks.MockMealPlanRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := newMealPlanService(mpRepo, groupRepo, nil, nil)

		mpRepo.On("GetMealPlanByID", ctx, mpID).Return(nil, fmt.Errorf("meal plan not found"))

		_, err := svc.GetMealPlan(ctx, user, mpID)
		require.Error(t, err)
		assert.Equal(t, api.ErrNotFound, err)
	})

	t.Run("non-member denied after found", func(t *testing.T) {
		mpRepo := new(mocks.MockMealPlanRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := newMealPlanService(mpRepo, groupRepo, nil, nil)

		mpRepo.On("GetMealPlanByID", ctx, mpID).Return(&models.MealPlan{ID: mpID, GroupID: groupID}, nil)
		groupRepo.On("GetMembership", ctx, groupID, userID).Return(nil, pgx.ErrNoRows)

		_, err := svc.GetMealPlan(ctx, user, mpID)
		require.Error(t, err)
		var pe *api.PermissionDeniedError
		assert.ErrorAs(t, err, &pe)
	})
}

func TestMealPlanService_ListMealPlans(t *testing.T) {
	ctx := context.Background()
	groupID := uuid.New()
	userID := uuid.New()
	user := &models.User{ID: userID}

	from := time.Now()
	to := from.Add(7 * 24 * time.Hour)

	t.Run("success returns plans in range", func(t *testing.T) {
		mpRepo := new(mocks.MockMealPlanRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := newMealPlanService(mpRepo, groupRepo, nil, nil)

		plans := []models.MealPlan{
			{ID: uuid.New(), GroupID: groupID, Date: from.Add(1 * time.Hour)},
			{ID: uuid.New(), GroupID: groupID, Date: from.Add(25 * time.Hour)},
		}
		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		mpRepo.On("ListMealPlansByGroup", ctx, groupID, from, to).Return(plans, nil)

		result, err := svc.ListMealPlans(ctx, user, groupID, from, to)
		require.NoError(t, err)
		assert.Len(t, result, 2)
	})

	t.Run("non-member denied", func(t *testing.T) {
		mpRepo := new(mocks.MockMealPlanRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := newMealPlanService(mpRepo, groupRepo, nil, nil)

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(nil, pgx.ErrNoRows)

		_, err := svc.ListMealPlans(ctx, user, groupID, from, to)
		require.Error(t, err)
		var pe *api.PermissionDeniedError
		assert.ErrorAs(t, err, &pe)
	})
}

func TestMealPlanService_DeleteMealPlan(t *testing.T) {
	ctx := context.Background()
	groupID := uuid.New()
	userID := uuid.New()
	mpID := uuid.New()
	user := &models.User{ID: userID}

	t.Run("success", func(t *testing.T) {
		mpRepo := new(mocks.MockMealPlanRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := newMealPlanService(mpRepo, groupRepo, nil, nil)

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		mpRepo.On("GetMealPlanByID", ctx, mpID).Return(&models.MealPlan{ID: mpID, GroupID: groupID}, nil)
		mpRepo.On("DeleteMealPlan", ctx, mpID).Return(nil)

		err := svc.DeleteMealPlan(ctx, user, mpID)
		require.NoError(t, err)
	})

	t.Run("not found", func(t *testing.T) {
		mpRepo := new(mocks.MockMealPlanRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := newMealPlanService(mpRepo, groupRepo, nil, nil)

		mpRepo.On("GetMealPlanByID", ctx, mpID).Return(nil, fmt.Errorf("meal plan not found"))

		err := svc.DeleteMealPlan(ctx, user, mpID)
		require.Error(t, err)
		assert.Equal(t, api.ErrNotFound, err)
	})
}

func TestMealPlanService_GenerateShoppingList_BatchesRecipeAndIngredientQueries(t *testing.T) {
	ctx := context.Background()
	groupID := uuid.New()
	userID := uuid.New()
	user := &models.User{ID: userID}
	recipeID := uuid.New()
	listID := uuid.New()
	from := time.Date(2026, 6, 1, 0, 0, 0, 0, time.UTC)
	to := from.Add(7 * 24 * time.Hour)

	mpRepo := new(mocks.MockMealPlanRepo)
	groupRepo := new(mocks.MockGroupRepo)
	recipeRepo := new(mocks.MockRecipeRepo)
	listRepo := new(mocks.MockListRepo)
	svc := newMealPlanService(mpRepo, groupRepo, recipeRepo, listRepo)
	canonicalID := uuid.New()
	svc.SetCanonicalNameResolver(func(_ context.Context, gotGroupID uuid.UUID, name string) (*uuid.UUID, error) {
		assert.Equal(t, groupID, gotGroupID)
		assert.Equal(t, "Carrots", name)
		return &canonicalID, nil
	})

	plans := []models.MealPlan{{ID: uuid.New(), GroupID: groupID, RecipeID: &recipeID, Servings: 2, Date: from}}
	groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
	mpRepo.On("ListMealPlansByGroup", ctx, groupID, from, to).Return(plans, nil)
	recipeRepo.On("GetRecipeByID", ctx, recipeID).Return(&models.Recipe{ID: recipeID, UserID: userID}, nil)
	recipeRepo.On("GetRecipesByIDs", ctx, []uuid.UUID{recipeID}).Return(map[uuid.UUID]*models.Recipe{
		recipeID: {ID: recipeID, Title: "Soup", Servings: 4},
	}, nil)
	recipeRepo.On("ListIngredientsByRecipeIDs", ctx, []uuid.UUID{recipeID}).Return(map[uuid.UUID][]models.RecipeIngredient{
		recipeID: {{RecipeID: recipeID, Name: "Carrots", Quantity: "2", Unit: "pcs"}},
	}, nil)
	listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
	listRepo.On("ListItemsByList", ctx, listID, 0, 0).Return(nil, nil)
	listRepo.On("CreateItems", ctx, mock.MatchedBy(func(items []models.ListItem) bool {
		return len(items) == 1 &&
			items[0].Name == "Carrots" &&
			items[0].CanonicalItemID != nil &&
			*items[0].CanonicalItemID == canonicalID
	})).Return(nil)

	targetID := listID
	_, created, err := svc.GenerateShoppingList(ctx, user, groupID, from, to, &targetID)
	require.NoError(t, err)
	require.Len(t, created, 1)
	require.NotNil(t, created[0].CanonicalItemID)
	assert.Equal(t, canonicalID, *created[0].CanonicalItemID)
	recipeRepo.AssertNumberOfCalls(t, "GetRecipeByID", 1)
	recipeRepo.AssertNotCalled(t, "ListIngredients", ctx, recipeID)
	listRepo.AssertNotCalled(t, "CreateItem", ctx, mock.Anything)
}

// Two recipes spelling an ingredient differently become one line, and a row
// bought last trip on the reused list is restored rather than skipped.
func TestMealPlanService_GenerateShoppingList_MergesSpellingsAndRestoresChecked(t *testing.T) {
	ctx := context.Background()
	groupID := uuid.New()
	userID := uuid.New()
	user := &models.User{ID: userID}
	soupID := uuid.New()
	stewID := uuid.New()
	listID := uuid.New()
	onionRowID := uuid.New()
	from := time.Date(2026, 6, 1, 0, 0, 0, 0, time.UTC)
	to := from.Add(7 * 24 * time.Hour)

	mpRepo := new(mocks.MockMealPlanRepo)
	groupRepo := new(mocks.MockGroupRepo)
	recipeRepo := new(mocks.MockRecipeRepo)
	listRepo := new(mocks.MockListRepo)
	svc := newMealPlanService(mpRepo, groupRepo, recipeRepo, listRepo)
	hub, events := recordEvents(t)
	svc.SetHub(hub)

	plans := []models.MealPlan{
		{ID: uuid.New(), GroupID: groupID, RecipeID: &soupID, Servings: 2, Date: from},
		{ID: uuid.New(), GroupID: groupID, RecipeID: &stewID, Servings: 2, Date: from},
	}
	groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
	mpRepo.On("ListMealPlansByGroup", ctx, groupID, from, to).Return(plans, nil)
	recipeRepo.On("GetRecipeByID", ctx, mock.Anything).Return(&models.Recipe{UserID: userID}, nil)
	recipeRepo.On("GetRecipesByIDs", ctx, []uuid.UUID{soupID, stewID}).Return(map[uuid.UUID]*models.Recipe{
		soupID: {ID: soupID, Servings: 2},
		stewID: {ID: stewID, Servings: 2},
	}, nil)
	recipeRepo.On("ListIngredientsByRecipeIDs", ctx, []uuid.UUID{soupID, stewID}).Return(map[uuid.UUID][]models.RecipeIngredient{
		soupID: {
			{RecipeID: soupID, Name: "Onions", Quantity: "2"},
			{RecipeID: soupID, Name: "Carrots", Quantity: "3", Unit: "Pcs"},
		},
		stewID: {{RecipeID: stewID, Name: "onions ", Quantity: "1"}},
	}, nil)
	listRepo.On("GetListByID", ctx, listID).Return(&models.List{ID: listID, GroupID: groupID}, nil)
	listRepo.On("ListItemsByList", ctx, listID, 0, 0).Return([]models.ListItem{
		{ID: onionRowID, ListID: listID, Name: "onions", Quantity: 5, Checked: true},
	}, nil)
	listRepo.On("UpdateItem", ctx, mock.MatchedBy(func(item *models.ListItem) bool {
		return item.ID == onionRowID && !item.Checked && item.Quantity == 3
	})).Return(nil)
	listRepo.On("CreateItems", ctx, mock.MatchedBy(func(items []models.ListItem) bool {
		return len(items) == 1 && items[0].Name == "Carrots" && items[0].Unit == "Pcs"
	})).Return(nil)

	targetID := listID
	_, created, err := svc.GenerateShoppingList(ctx, user, groupID, from, to, &targetID)
	require.NoError(t, err)
	assert.Len(t, created, 2)
	listRepo.AssertExpectations(t)
	// The reused list is not new; the added and the un-ticked rows are.
	assert.Equal(t, []string{"list:item_created", "list:item_updated"}, eventTypes(events()))
	assert.Equal(t, onionRowID.String(), events()[1].Payload["item_id"])
}
