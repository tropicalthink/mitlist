package handlers

import (
	"context"
	"encoding/json"
	"net/http"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
)

// recipeVisWorld is two households. Alice is in both; Bob only in Flat 1.
type recipeVisWorld struct {
	alice, bob       *models.User
	flat1, flat2     *models.Group
	aliceTok, bobTok string
}

func newRecipeVisWorld(t *testing.T) recipeVisWorld {
	t.Helper()
	clearTables(t)
	ctx := context.Background()
	w := recipeVisWorld{
		alice: createTestUser(t, "alice-recipevis@example.com", "password123!"),
		bob:   createTestUser(t, "bob-recipevis@example.com", "password123!"),
	}
	groups := newTestGroupRepo()
	w.flat1 = &models.Group{Name: "Flat 1", Currency: "EUR", CreatedBy: w.alice.ID}
	require.NoError(t, groups.CreateGroup(ctx, w.flat1))
	w.flat2 = &models.Group{Name: "Flat 2", Currency: "EUR", CreatedBy: w.alice.ID}
	require.NoError(t, groups.CreateGroup(ctx, w.flat2))
	addTestMembership(t, w.flat1.ID, w.alice.ID, "admin")
	addTestMembership(t, w.flat1.ID, w.bob.ID, "member")
	addTestMembership(t, w.flat2.ID, w.alice.ID, "admin")
	w.aliceTok, w.bobTok = generateTestToken(w.alice.ID), generateTestToken(w.bob.ID)
	return w
}

// recipe stores a recipe owned by owner. A nil group makes it private.
func (w recipeVisWorld) recipe(t *testing.T, owner *models.User, title string, group *uuid.UUID) *models.Recipe {
	t.Helper()
	rec := &models.Recipe{UserID: owner.ID, Title: title, Description: title + " method", Servings: 2, Visibility: models.RecipeVisibilityPrivate}
	if group != nil {
		rec.Visibility, rec.GroupID = models.RecipeVisibilityHousehold, group
	}
	require.NoError(t, newTestRecipeRepo().CreateRecipe(context.Background(), rec))
	return rec
}

func recipeVisActivityRouter() chi.Router {
	h := NewActivityHandler(services.NewActivityService(newTestActivityRepo(), newTestGroupRepo()))
	r := chi.NewRouter()
	r.Use(testAuthMiddleware)
	r.Route("/api/v1", h.RegisterRoutes)
	return r
}

// The household feed lists a recipe only when every member can open it:
// a private recipe, or one shared with another household, never appears.
func TestActivityFeed_ListsOnlyRecipesTheReaderCanOpen(t *testing.T) {
	w := newRecipeVisWorld(t)
	shared := w.recipe(t, w.alice, "Flat 1 lasagne", &w.flat1.ID)
	private := w.recipe(t, w.alice, "PRIVATE surprise menu for Bob", nil)
	elsewhere := w.recipe(t, w.alice, "FLAT2-ONLY stew", &w.flat2.ID)

	activity := recipeVisActivityRouter()
	rec := execRequest(t, activity, http.MethodGet, "/api/v1/activity?group_id="+w.flat1.ID.String()+"&limit=50", nil, w.bobTok)
	requireStatus(t, rec, http.StatusOK)
	var feed struct {
		Events []models.ActivityEvent `json:"events"`
	}
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &feed))

	recipes, _ := newRecipeRouter(t)
	var listed []string
	for _, e := range feed.Events {
		if e.EntityType != "recipe" {
			continue
		}
		listed = append(listed, e.EntityId)
		got := execRequest(t, recipes, http.MethodGet, "/api/v1/recipes/"+e.EntityId, nil, w.bobTok)
		assert.Equal(t, http.StatusOK, got.Code, "feed lists %q, which Bob cannot open", e.Title)
	}
	assert.Equal(t, []string{shared.ID.String()}, listed)
	assert.NotContains(t, rec.Body.String(), private.Title)
	assert.NotContains(t, rec.Body.String(), elsewhere.Title)
}
