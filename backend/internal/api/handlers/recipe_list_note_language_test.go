package handlers

import (
	"context"
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// A list item added from a recipe carries a note naming the recipe, written
// in the language of the person who added it, as the app writes it, not in
// English for everyone.
func TestRecipeListNoteIsInTheAddersLanguage(t *testing.T) {
	clearTables(t)
	router, _ := newRecipeRouter(t)
	ctx := context.Background()
	now := time.Now().UTC()
	user := createTestUser(t, "rezept@example.com", "Password123!")
	_, err := testDB.Exec(ctx, "UPDATE users SET language = 'de' WHERE id = $1", user.ID)
	require.NoError(t, err)
	token := generateTestToken(user.ID)

	groupRepo := newTestGroupRepo()
	group := &models.Group{ID: uuid.New(), Name: "Home", CreatedBy: user.ID, CreatedAt: now, UpdatedAt: now}
	require.NoError(t, groupRepo.CreateGroup(ctx, group))
	require.NoError(t, groupRepo.CreateMembership(ctx, &models.GroupMembership{
		ID: uuid.New(), GroupID: group.ID, UserID: user.ID, Role: "admin", JoinedAt: now,
	}))

	recipeRepo := newTestRecipeRepo()
	rcp := &models.Recipe{ID: uuid.New(), UserID: user.ID, Title: "Pfannkuchen", Servings: 2, CreatedAt: now, UpdatedAt: now}
	require.NoError(t, recipeRepo.CreateRecipe(ctx, rcp))
	require.NoError(t, recipeRepo.CreateIngredient(ctx, &models.RecipeIngredient{
		ID: uuid.New(), RecipeID: rcp.ID, Name: "Mehl", Quantity: "200", Unit: "g", Position: 1,
	}))

	listRepo := newTestListRepo()
	for _, path := range []string{"add-to-list", "add-missing-to-list"} {
		lst := &models.List{ID: uuid.New(), GroupID: group.ID, Name: path, Type: "shopping", CreatedAt: now, UpdatedAt: now}
		require.NoError(t, listRepo.CreateList(ctx, lst))

		rec := execRequest(t, router, "POST", "/api/v1/recipes/"+rcp.ID.String()+"/"+path,
			map[string]any{"list_id": lst.ID.String()}, token)
		requireStatus(t, rec, http.StatusOK)
		var resp struct {
			Added []models.ListItem `json:"added"`
		}
		parseJSONResponse(t, rec, &resp)
		require.Len(t, resp.Added, 1, path)
		require.Equal(t, "Aus dem Rezept: Pfannkuchen", resp.Added[0].Note, path)
	}
}
