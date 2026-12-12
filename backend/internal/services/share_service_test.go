package services

import (
	"context"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories/mocks"
)

func TestShareService_ParseSharedText(t *testing.T) {
	svc := NewShareService(nil, nil, nil)

	t.Run("success with url", func(t *testing.T) {
		parsed, err := svc.ParseSharedText("Check this out\nhttps://example.com/recipe")
		require.NoError(t, err)
		assert.Equal(t, "Check this out", parsed.Title)
		assert.Equal(t, "https://example.com/recipe", parsed.URL)
	})

	t.Run("empty text", func(t *testing.T) {
		_, err := svc.ParseSharedText("")
		require.Error(t, err)
		assert.IsType(t, &api.ValidationError{}, err)
	})
}

func TestShareService_CreateListFromShare(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()
	groupID := uuid.New()

	t.Run("success", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		recipeRepo := new(mocks.MockRecipeRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewShareService(listRepo, recipeRepo, groupRepo)
		hub, events := recordEvents(t)
		svc.SetHub(hub)

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(&models.GroupMembership{Role: "member"}, nil)
		listRepo.On("CreateList", ctx, mock.AnythingOfType("*models.List")).Return(nil)
		listRepo.On("CreateItem", ctx, mock.AnythingOfType("*models.ListItem")).Return(nil)

		list, items, err := svc.CreateListFromShare(ctx, userID, groupID, "Milk\nEggs\nBread")
		require.NoError(t, err)
		assert.NotNil(t, list)
		assert.Equal(t, "Milk", list.Name)
		assert.Len(t, items, 2)
		assert.Equal(t, []string{"list:created", "list:item_created", "list:item_created"}, eventTypes(events()))
		for _, e := range events() {
			assert.Equal(t, groupID.String(), e.GroupID)
		}
	})

	t.Run("not a member", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		recipeRepo := new(mocks.MockRecipeRepo)
		groupRepo := new(mocks.MockGroupRepo)
		svc := NewShareService(listRepo, recipeRepo, groupRepo)

		groupRepo.On("GetMembership", ctx, groupID, userID).Return(nil, &api.PermissionDeniedError{Message: "not a member"})

		_, _, err := svc.CreateListFromShare(ctx, userID, groupID, "Milk\nEggs\nBread")
		require.Error(t, err)
		assert.IsType(t, &api.PermissionDeniedError{}, err)
	})
}

func TestShareService_CreateRecipeFromShare(t *testing.T) {
	ctx := context.Background()
	userID := uuid.New()

	t.Run("success", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		recipeRepo := new(mocks.MockRecipeRepo)
		svc := NewShareService(listRepo, recipeRepo, nil)

		recipeRepo.On("CreateRecipe", ctx, mock.AnythingOfType("*models.Recipe")).Return(nil)

		recipe, err := svc.CreateRecipeFromShare(ctx, userID, "Amazing Pasta\nhttps://example.com")
		require.NoError(t, err)
		assert.Equal(t, "Amazing Pasta", recipe.Title)
	})

	// A German reader shares a link: the recipe keeps their words as they
	// were and the link as its source, with no English line added.
	t.Run("link becomes the source, not an English line", func(t *testing.T) {
		listRepo := new(mocks.MockListRepo)
		recipeRepo := new(mocks.MockRecipeRepo)
		svc := NewShareService(listRepo, recipeRepo, nil)

		recipeRepo.On("CreateRecipe", ctx, mock.AnythingOfType("*models.Recipe")).Return(nil)

		shared := "Pfannkuchen\nhttps://example.com/pfannkuchen"
		recipe, err := svc.CreateRecipeFromShare(ctx, userID, shared)
		require.NoError(t, err)
		assert.Equal(t, shared, recipe.Description)
		assert.Equal(t, "https://example.com/pfannkuchen", recipe.SourceURL)
	})
}
