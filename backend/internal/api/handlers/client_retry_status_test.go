package handlers

import (
	"context"
	"net/http"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
)

// The app retries a 5xx and holds every queued write behind it, so a
// request that repeats one already applied, or names something a housemate
// removed, must get an answer the app acts on (2xx, 404 or 409), never 500.

func newRetryHousehold(t *testing.T, owner *models.User, name string) *models.Group {
	t.Helper()
	group := &models.Group{Name: name, Currency: "EUR", CreatedBy: owner.ID}
	require.NoError(t, newTestGroupRepo().CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, owner.ID, "admin")
	return group
}

// A shop or product created twice (an offline create sent again after the
// first answer was lost) answers with the one already there.
func TestCreatingAShopOrProductTwiceAnswersTheExistingOne(t *testing.T) {
	clearTables(t)
	router, _ := newListRouter(t)
	user := createTestUser(t, "twice-shop@example.com", "Password123!")
	token := generateTestToken(user.ID)
	group := newRetryHousehold(t, user, "Home")

	var shops [2]models.ShoppingLocation
	for i := range shops {
		rec := execRequest(t, router, http.MethodPost, "/api/v1/shopping-locations", map[string]any{
			"group_id": group.ID, "name": "Corner shop",
		}, token)
		requireStatus(t, rec, http.StatusCreated)
		parseJSONResponse(t, rec, &shops[i])
	}
	require.Equal(t, shops[0].ID, shops[1].ID)

	var products [2]models.Product
	for i := range products {
		rec := execRequest(t, router, http.MethodPost, "/api/v1/products", map[string]any{
			"group_id": group.ID, "name": "Flour", "unit": "kg", "store_id": shops[0].ID,
		}, token)
		requireStatus(t, rec, http.StatusCreated)
		parseJSONResponse(t, rec, &products[i])
	}
	require.Equal(t, products[0].ID, products[1].ID)

	rec := execRequest(t, router, http.MethodGet, "/api/v1/products?group_id="+group.ID.String(), nil, token)
	requireStatus(t, rec, http.StatusOK)
	var listed []models.Product
	parseJSONResponse(t, rec, &listed)
	require.Len(t, listed, 1)
	require.Equal(t, products[0].ID, listed[0].ID)
	require.Equal(t, "kg", listed[0].Unit)
	require.NotNil(t, listed[0].StoreID)
	require.Equal(t, shops[0].ID, *listed[0].StoreID)

	// A shop of another household is not one this product can be bought at.
	elsewhere := newRetryHousehold(t, user, "Cabin")
	rec = execRequest(t, router, http.MethodPost, "/api/v1/shopping-locations", map[string]any{
		"group_id": elsewhere.ID, "name": "Village shop",
	}, token)
	requireStatus(t, rec, http.StatusCreated)
	var village models.ShoppingLocation
	parseJSONResponse(t, rec, &village)
	rec = execRequest(t, router, http.MethodPost, "/api/v1/products", map[string]any{
		"group_id": group.ID, "name": "Eggs", "store_id": village.ID,
	}, token)
	requireStatus(t, rec, http.StatusNotFound)
}

func newMealPlanAPIRouter() chi.Router {
	svc := services.NewMealPlanService(repositories.NewMealPlanRepo(testDB), newTestGroupRepo(), newTestRecipeRepo(), newTestListRepo())
	r := chi.NewRouter()
	r.Use(testAuthMiddleware)
	r.Route("/api/v1", NewMealPlanHandler(svc).RegisterRoutes)
	return r
}

// A slot already planned answers 409; a recipe that is gone answers 404.
func TestPlanningAMealAnswersConflictOrNotFound(t *testing.T) {
	clearTables(t)
	router := newMealPlanAPIRouter()
	user := createTestUser(t, "meal-slot@example.com", "Password123!")
	token := generateTestToken(user.ID)
	group := newRetryHousehold(t, user, "Home")
	recipe := &models.Recipe{UserID: user.ID, Title: "Soup", Servings: 2, Visibility: models.RecipeVisibilityHousehold, GroupID: &group.ID}
	require.NoError(t, newTestRecipeRepo().CreateRecipe(context.Background(), recipe))

	plan := map[string]any{"group_id": group.ID, "date": "2026-12-20", "slot": "dinner", "recipe_id": recipe.ID, "servings": 2}
	rec := execRequest(t, router, http.MethodPost, "/api/v1/meal-plans", plan, token)
	requireStatus(t, rec, http.StatusCreated)
	rec = execRequest(t, router, http.MethodPost, "/api/v1/meal-plans", plan, token)
	requireStatus(t, rec, http.StatusConflict)
	require.Equal(t, "conflict", parseErrorResponse(t, rec)["error"])

	plan["slot"] = "lunch"
	plan["recipe_id"] = uuid.New()
	rec = execRequest(t, router, http.MethodPost, "/api/v1/meal-plans", plan, token)
	requireStatus(t, rec, http.StatusNotFound)
	require.Equal(t, "not_found", parseErrorResponse(t, rec)["error"])
}

func TestRemovingARecipeFromACookbookTwiceAnswersNotFound(t *testing.T) {
	clearTables(t)
	router, _ := newRecipeRouter(t)
	user := createTestUser(t, "cookbook-twice@example.com", "Password123!")
	token := generateTestToken(user.ID)
	recipe := &models.Recipe{UserID: user.ID, Title: "Toast", Servings: 1, Visibility: models.RecipeVisibilityPrivate}
	require.NoError(t, newTestRecipeRepo().CreateRecipe(context.Background(), recipe))

	rec := execRequest(t, router, http.MethodPost, "/api/v1/collections", map[string]any{"name": "Breakfast"}, token)
	requireStatus(t, rec, http.StatusCreated)
	var cookbook models.Collection
	parseJSONResponse(t, rec, &cookbook)
	entry := "/api/v1/collections/" + cookbook.ID.String() + "/recipes"
	rec = execRequest(t, router, http.MethodPost, entry, map[string]any{"recipe_id": recipe.ID}, token)
	requireStatus(t, rec, http.StatusNoContent)

	rec = execRequest(t, router, http.MethodDelete, entry+"/"+recipe.ID.String(), nil, token)
	requireStatus(t, rec, http.StatusNoContent)
	rec = execRequest(t, router, http.MethodDelete, entry+"/"+recipe.ID.String(), nil, token)
	requireStatus(t, rec, http.StatusNotFound)
}

func TestSplitsOfADeletedExpenseAnswerNotFound(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	token := generateTestToken(h.admin.ID)

	rec := execRequest(t, router, http.MethodPost, "/api/v1/expenses", map[string]any{
		"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 1000, "currency": "USD", "description": "Milk",
		"split_user_ids": []uuid.UUID{h.admin.ID, h.member.ID},
	}, token)
	requireStatus(t, rec, http.StatusCreated)
	var exp models.Expense
	parseJSONResponse(t, rec, &exp)

	rec = execRequest(t, router, http.MethodDelete, "/api/v1/expenses/"+exp.ID.String(), nil, token)
	requireStatus(t, rec, http.StatusNoContent)
	rec = execRequest(t, router, http.MethodGet, "/api/v1/expenses/"+exp.ID.String()+"/splits", nil, token)
	requireStatus(t, rec, http.StatusNotFound)
}

func TestDeletingADeviceTokenTwiceAnswersNotFound(t *testing.T) {
	clearTables(t)
	router, _ := newAuthRouter(t)
	user := createTestUser(t, "device-twice@example.com", "Password123!")
	token := generateTestToken(user.ID)

	rec := execRequest(t, router, http.MethodPost, "/api/v1/auth/device-tokens", map[string]any{
		"platform": "android", "token": "fcm-token-deleted-twice",
	}, token)
	requireStatus(t, rec, http.StatusCreated)
	var device struct {
		ID uuid.UUID `json:"id"`
	}
	parseJSONResponse(t, rec, &device)

	path := "/api/v1/auth/device-tokens/" + device.ID.String()
	rec = execRequest(t, router, http.MethodDelete, path, nil, token)
	requireStatus(t, rec, http.StatusNoContent)
	rec = execRequest(t, router, http.MethodDelete, path, nil, token)
	requireStatus(t, rec, http.StatusNotFound)
}

// A negative offset reads from the start, as the other list endpoints do.
func TestNegativeOffsetReadsFromTheStart(t *testing.T) {
	finance, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	token := generateTestToken(h.admin.ID)
	chores, _ := newChoreRouter(t)
	templates, _ := newTemplateRouter(t)

	rec := execRequest(t, chores, http.MethodPost, "/api/v1/chores", map[string]any{
		"group_id": h.group.ID, "name": "Vacuum", "rotation_type": "round_robin", "frequency": "weekly", "is_active": true,
	}, token)
	requireStatus(t, rec, http.StatusCreated)
	var chore models.Chore
	parseJSONResponse(t, rec, &chore)

	group := h.group.ID.String()
	for _, c := range []struct {
		router http.Handler
		path   string
	}{
		{finance, "/api/v1/finance/settlements?group_id=" + group + "&offset=-1"},
		{finance, "/api/v1/recurring-expenses?group_id=" + group + "&offset=-1"},
		{chores, "/api/v1/chores/" + chore.ID.String() + "/assignments?offset=-1"},
		{templates, "/api/v1/chore-templates?group_id=" + group + "&offset=-1"},
	} {
		rec := execRequest(t, c.router, http.MethodGet, c.path, nil, token)
		require.Equalf(t, http.StatusOK, rec.Code, "%s: %s", c.path, rec.Body.String())
	}
}
