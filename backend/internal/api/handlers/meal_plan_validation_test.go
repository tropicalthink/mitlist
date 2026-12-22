package handlers

import (
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// A meal plan serves at least one person and is cooked by a member of its
// household; a stranger as cook, or zero or fewer servings, is refused.
func TestMealPlanValidation_ServingsAndCook(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	w := newRecipeVisWorld(t)
	stranger := createTestUser(t, "stranger-mp@example.com", "password123!")
	soup := w.recipe(t, w.alice, "Soup", &w.flat1.ID)
	r, _ := newMealPlanRouter(t)
	today := time.Now().Format(time.DateOnly)

	for _, body := range []map[string]any{
		{"group_id": w.flat1.ID, "date": today, "recipe_id": soup.ID, "cook_user_id": stranger.ID},
		{"group_id": w.flat1.ID, "date": today, "recipe_id": soup.ID, "servings": -2},
	} {
		rec := execRequest(t, r, http.MethodPost, "/meal-plans", body, w.aliceTok)
		require.Equal(t, http.StatusBadRequest, rec.Code, "%v: %s", body, rec.Body.String())
	}

	rec := execRequest(t, r, http.MethodPost, "/meal-plans", map[string]any{
		"group_id": w.flat1.ID, "date": today, "recipe_id": soup.ID, "cook_user_id": w.bob.ID,
	}, w.aliceTok)
	requireStatus(t, rec, http.StatusCreated)
	var plan models.MealPlan
	parseJSONResponse(t, rec, &plan)

	for _, body := range []map[string]any{
		{"servings": 0},
		{"servings": -1},
		{"cook_user_id": stranger.ID},
		{"cook_user_id": uuid.New()},
	} {
		rec = execRequest(t, r, http.MethodPatch, "/meal-plans/"+plan.ID.String(), body, w.aliceTok)
		require.Equal(t, http.StatusBadRequest, rec.Code, "%v: %s", body, rec.Body.String())
	}
	rec = execRequest(t, r, http.MethodPatch, "/meal-plans/"+plan.ID.String(),
		map[string]any{"servings": 4, "cook_user_id": w.alice.ID}, w.aliceTok)
	requireStatus(t, rec, http.StatusOK)
}

// The household's feed says who planned a meal: not the cook they gave it to,
// and not nobody when it has none.
func TestMealPlan_FeedNamesWhoPlannedIt(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	w := newRecipeVisWorld(t)
	soup := w.recipe(t, w.alice, "Soup", &w.flat1.ID)
	r, _ := newMealPlanRouter(t)
	today := time.Now().Format(time.DateOnly)
	for slot, cook := range map[string]*uuid.UUID{"lunch": nil, "dinner": &w.bob.ID} {
		rec := execRequest(t, r, http.MethodPost, "/meal-plans", map[string]any{
			"group_id": w.flat1.ID, "date": today, "slot": slot, "recipe_id": soup.ID, "cook_user_id": cook,
		}, w.aliceTok)
		requireStatus(t, rec, http.StatusCreated)
	}

	rec := execRequest(t, recipeVisActivityRouter(), http.MethodGet, "/api/v1/activity?group_id="+w.flat1.ID.String()+"&limit=50", nil, w.bobTok)
	requireStatus(t, rec, http.StatusOK)
	var feed struct {
		Events []models.ActivityEvent `json:"events"`
	}
	parseJSONResponse(t, rec, &feed)
	planned := 0
	for _, e := range feed.Events {
		if e.Type == "meal_plan_created" {
			planned++
			require.Equal(t, &w.alice.ID, e.UserID)
		}
	}
	require.Equal(t, 2, planned)
}

// Adding a recipe to a list for zero or fewer servings is refused rather than
// adding nothing (or negative amounts).
func TestRecipeAddToList_RefusesNonPositiveServings(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	w := newRecipeVisWorld(t)
	soup := w.recipe(t, w.alice, "Soup", &w.flat1.ID)
	r, _ := newRecipeRouter(t)
	for _, servings := range []int{0, -3} {
		rec := execRequest(t, r, http.MethodPost, "/api/v1/recipes/"+soup.ID.String()+"/add-to-list",
			map[string]any{"list_id": uuid.New(), "servings": servings}, w.aliceTok)
		require.Equal(t, http.StatusBadRequest, rec.Code, "servings %d: %s", servings, rec.Body.String())
	}
}
