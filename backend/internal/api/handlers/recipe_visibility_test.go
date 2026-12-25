package handlers

import (
	"context"
	"encoding/json"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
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

// A cookbook lists only the recipes its reader can open now. An entry the
// reader lost access to is hidden, not removed: it comes back with access.
func TestCollectionRecipes_ListsOnlyRecipesTheReaderCanOpen(t *testing.T) {
	w := newRecipeVisWorld(t)
	ctx := context.Background()
	lasagne := w.recipe(t, w.alice, "Alice household lasagne", &w.flat1.ID)
	curry := w.recipe(t, w.alice, "Alice curry, later private", &w.flat1.ID)
	toast := w.recipe(t, w.bob, "Bob own toast", nil)
	router, _ := newRecipeRouter(t)

	rec := execRequest(t, router, http.MethodPost, "/api/v1/collections", map[string]any{"name": "Bob favourites"}, w.bobTok)
	requireStatus(t, rec, http.StatusCreated)
	var cookbook models.Collection
	parseJSONResponse(t, rec, &cookbook)
	for _, r := range []*models.Recipe{lasagne, curry, toast} {
		rec = execRequest(t, router, http.MethodPost, "/api/v1/collections/"+cookbook.ID.String()+"/recipes", map[string]any{"recipe_id": r.ID}, w.bobTok)
		requireStatus(t, rec, http.StatusNoContent)
	}

	listed := func() []string {
		t.Helper()
		rec := execRequest(t, router, http.MethodGet, "/api/v1/collections/"+cookbook.ID.String()+"/recipes", nil, w.bobTok)
		requireStatus(t, rec, http.StatusOK)
		var got []models.Recipe
		parseJSONResponse(t, rec, &got)
		titles := make([]string, 0, len(got))
		for _, r := range got {
			titles = append(titles, r.Title)
		}
		return titles
	}
	require.ElementsMatch(t, []string{lasagne.Title, curry.Title, toast.Title}, listed())

	// Alice makes the curry private, then Bob leaves Flat 1.
	_, err := testDB.Exec(ctx, "UPDATE recipes SET visibility = 'private', group_id = NULL WHERE id = $1", curry.ID)
	require.NoError(t, err)
	_, err = testDB.Exec(ctx, "UPDATE group_memberships SET left_at = now() WHERE group_id = $1 AND user_id = $2", w.flat1.ID, w.bob.ID)
	require.NoError(t, err)
	for _, r := range []*models.Recipe{lasagne, curry} {
		requireStatus(t, execRequest(t, router, http.MethodGet, "/api/v1/recipes/"+r.ID.String(), nil, w.bobTok), http.StatusForbidden)
	}
	assert.Equal(t, []string{toast.Title}, listed())

	// Back in Flat 1, the lasagne Bob filed is there again.
	_, err = testDB.Exec(ctx, "UPDATE group_memberships SET left_at = NULL WHERE group_id = $1 AND user_id = $2", w.flat1.ID, w.bob.ID)
	require.NoError(t, err)
	assert.ElementsMatch(t, []string{lasagne.Title, toast.Title}, listed())
}

func recipeVisMealPlanRouter(dispatcher services.NotificationDispatcher) chi.Router {
	svc := services.NewMealPlanService(repositories.NewMealPlanRepo(testDB), newTestGroupRepo(), newTestRecipeRepo(), newTestListRepo())
	if dispatcher != nil {
		svc.SetDispatcher(dispatcher)
	}
	h := NewMealPlanHandler(svc)
	r := chi.NewRouter()
	r.Use(testAuthMiddleware)
	r.Route("/api/v1", h.RegisterRoutes)
	return r
}

func (w recipeVisWorld) ingredient(t *testing.T, recipe *models.Recipe, name string) {
	t.Helper()
	require.NoError(t, newTestRecipeRepo().CreateIngredient(context.Background(), &models.RecipeIngredient{RecipeID: recipe.ID, Name: name, Quantity: "1", Unit: "kg"}))
}

// A meal plan belongs to the household. A member who plans their private
// recipe does not lock the others out of the plan, and the others do not get
// that recipe's ingredients.
func TestMealPlan_PrivateRecipeNeitherBlocksNorLeaksToTheHousehold(t *testing.T) {
	w := newRecipeVisWorld(t)
	curry := w.recipe(t, w.alice, "Alice private curry", nil)
	w.ingredient(t, curry, "Secret basmati")
	soup := w.recipe(t, w.alice, "Flat 1 soup", &w.flat1.ID)
	w.ingredient(t, soup, "Carrots")
	router := recipeVisMealPlanRouter(nil)
	day := time.Now().UTC().Format("2006-01-02")

	plan := func(recipe *models.Recipe, slot string) models.MealPlan {
		t.Helper()
		rec := execRequest(t, router, http.MethodPost, "/api/v1/meal-plans", map[string]any{"group_id": w.flat1.ID, "date": day, "slot": slot, "recipe_id": recipe.ID, "servings": 2}, w.aliceTok)
		requireStatus(t, rec, http.StatusCreated)
		var mp models.MealPlan
		parseJSONResponse(t, rec, &mp)
		return mp
	}
	curryPlan := plan(curry, "dinner")
	soupPlan := plan(soup, "lunch")

	rec := execRequest(t, router, http.MethodPatch, "/api/v1/meal-plans/"+curryPlan.ID.String(), map[string]any{"servings": 4}, w.bobTok)
	assert.Equal(t, http.StatusOK, rec.Code, "Bob PATCH servings: %s", rec.Body.String())

	generate := map[string]any{"group_id": w.flat1.ID, "from": day, "to": day}
	rec = execRequest(t, router, http.MethodPost, "/api/v1/meal-plans/generate-shopping-list", generate, w.bobTok)
	assert.Equal(t, http.StatusOK, rec.Code, "Bob generate: %s", rec.Body.String())
	assert.Contains(t, rec.Body.String(), "Carrots")
	assert.NotContains(t, rec.Body.String(), "Secret basmati")

	// Choosing a recipe for a plan still takes being able to open it.
	rec = execRequest(t, router, http.MethodPatch, "/api/v1/meal-plans/"+soupPlan.ID.String(), map[string]any{"recipe_id": curry.ID}, w.bobTok)
	requireStatus(t, rec, http.StatusForbidden)

	rec = execRequest(t, router, http.MethodPost, "/api/v1/meal-plans/generate-shopping-list", generate, w.aliceTok)
	requireStatus(t, rec, http.StatusOK)
	assert.Contains(t, rec.Body.String(), "Secret basmati")
}

type recipeVisDispatcher struct{ payloads []models.NotificationPayload }

func (d *recipeVisDispatcher) DispatchToGroup(_ context.Context, _, _ uuid.UUID, _, _, _ string, p models.NotificationPayload) error {
	d.payloads = append(d.payloads, p)
	return nil
}

func (d *recipeVisDispatcher) DispatchToUsers(_ context.Context, _ []uuid.UUID, _ uuid.UUID, _, _, _ string, p models.NotificationPayload) error {
	d.payloads = append(d.payloads, p)
	return nil
}

// The household sees every plan, but a recipe's title is the recipe's
// content: whoever cannot open the recipe sees the plan without it.
func TestMealPlan_HouseholdSurfacesShowOnlyRecipesTheReaderCanOpen(t *testing.T) {
	w := newRecipeVisWorld(t)
	curry := w.recipe(t, w.alice, "Alice private curry", nil)
	soup := w.recipe(t, w.alice, "Flat 1 soup", &w.flat1.ID)
	sent := &recipeVisDispatcher{}
	plans := recipeVisMealPlanRouter(sent)
	day := time.Now().UTC().Format("2006-01-02")
	for slot, recipe := range map[string]*models.Recipe{"dinner": curry, "lunch": soup} {
		rec := execRequest(t, plans, http.MethodPost, "/api/v1/meal-plans", map[string]any{"group_id": w.flat1.ID, "date": day, "slot": slot, "recipe_id": recipe.ID, "servings": 2}, w.aliceTok)
		requireStatus(t, rec, http.StatusCreated)
	}

	t.Run("notifications to the household", func(t *testing.T) {
		newsSaved(t)
		var named []string
		for _, p := range sent.payloads {
			named = append(named, p.ItemName)
		}
		assert.Contains(t, named, soup.Title)
		assert.NotContains(t, named, curry.Title)
	})

	t.Run("activity feed", func(t *testing.T) {
		rec := execRequest(t, recipeVisActivityRouter(), http.MethodGet, "/api/v1/activity?group_id="+w.flat1.ID.String()+"&limit=50", nil, w.bobTok)
		requireStatus(t, rec, http.StatusOK)
		assert.Equal(t, 2, strings.Count(rec.Body.String(), "meal_plan_created"))
		assert.Contains(t, rec.Body.String(), soup.Title)
		assert.NotContains(t, rec.Body.String(), curry.Title)
	})

	t.Run("calendar", func(t *testing.T) {
		svc := services.NewCalendarService(repositories.NewMealPlanRepo(testDB), newTestRecipeRepo(), newTestChoreRepo(), newTestFinanceRepo(), newTestGroupRepo(), repositories.NewPinwallRepository(testDB), newTestListRepo())
		h := NewCalendarHandler(svc)
		calendar := chi.NewRouter()
		calendar.Use(testAuthMiddleware)
		calendar.Route("/api/v1", h.RegisterRoutes)
		path := "/api/v1/calendar?group_id=" + w.flat1.ID.String() + "&from=" + day + "&to=" + day

		rec := execRequest(t, calendar, http.MethodGet, path, nil, w.bobTok)
		requireStatus(t, rec, http.StatusOK)
		assert.Equal(t, 2, strings.Count(rec.Body.String(), "\"meal_plan_id\""))
		assert.Contains(t, rec.Body.String(), soup.Title)
		assert.NotContains(t, rec.Body.String(), curry.Title)

		rec = execRequest(t, calendar, http.MethodGet, path, nil, w.aliceTok)
		requireStatus(t, rec, http.StatusOK)
		assert.Contains(t, rec.Body.String(), curry.Title)
	})
}
