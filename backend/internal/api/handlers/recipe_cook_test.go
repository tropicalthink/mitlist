package handlers

import (
	"context"
	"fmt"
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
)

// cookedRecipe is what a recipe read says about its household's cooks.
type cookedRecipe struct {
	ID           uuid.UUID  `json:"id"`
	CookCount    *int       `json:"cook_count"`
	LastCookedAt *time.Time `json:"last_cooked_at"`
}

func recordCook(t *testing.T, w recipeVisWorld, tok string, recipe uuid.UUID, body map[string]any) (int, models.RecipeCook) {
	t.Helper()
	router, _ := newRecipeRouter(t)
	rec := execRequest(t, router, http.MethodPost, "/api/v1/recipes/"+recipe.String()+"/cooks", body, tok)
	var cook models.RecipeCook
	if rec.Code < 300 {
		parseJSONResponse(t, rec, &cook)
	}
	return rec.Code, cook
}

func readRecipe(t *testing.T, tok, path string) cookedRecipe {
	t.Helper()
	router, _ := newRecipeRouter(t)
	rec := execRequest(t, router, http.MethodGet, path, nil, tok)
	requireStatus(t, rec, http.StatusOK)
	var got cookedRecipe
	parseJSONResponse(t, rec, &got)
	return got
}

func listedCooks(t *testing.T, tok string, group uuid.UUID) []uuid.UUID {
	t.Helper()
	router, _ := newRecipeRouter(t)
	rec := execRequest(t, router, http.MethodGet, "/api/v1/recipes/cooks?group_id="+group.String(), nil, tok)
	requireStatus(t, rec, http.StatusOK)
	var cooks []models.RecipeCook
	parseJSONResponse(t, rec, &cooks)
	ids := make([]uuid.UUID, 0, len(cooks))
	for _, c := range cooks {
		ids = append(ids, c.RecipeID)
	}
	return ids
}

// A recorded cook shows on every read of the recipe for that household, and
// the same cook sent again (an outbox replay) is still one cook.
func TestRecipeCooks_RecordedOnceAndReadBack(t *testing.T) {
	w := newRecipeVisWorld(t)
	lasagne := w.recipe(t, w.alice, "Lasagne", &w.flat1.ID)
	id := uuid.New()
	at := time.Now().UTC().Add(-48 * time.Hour).Truncate(time.Second)
	body := map[string]any{"id": id, "group_id": w.flat1.ID, "cooked_at": at, "servings": 4}

	code, first := recordCook(t, w, w.bobTok, lasagne.ID, body)
	assert.Equal(t, http.StatusCreated, code)
	assert.Equal(t, id, first.ID)
	code, again := recordCook(t, w, w.bobTok, lasagne.ID, body)
	assert.Equal(t, http.StatusOK, code)
	assert.Equal(t, id, again.ID)

	one := readRecipe(t, w.aliceTok, "/api/v1/recipes/"+lasagne.ID.String()+"?group_id="+w.flat1.ID.String())
	require.NotNil(t, one.CookCount)
	assert.Equal(t, 1, *one.CookCount)
	require.NotNil(t, one.LastCookedAt)
	assert.True(t, at.Equal(*one.LastCookedAt), "last cooked %v, want %v", one.LastCookedAt, at)

	// Without group_id, a household recipe counts its own household's cooks.
	own := readRecipe(t, w.aliceTok, "/api/v1/recipes/"+lasagne.ID.String())
	require.NotNil(t, own.CookCount)
	assert.Equal(t, 1, *own.CookCount)

	router, _ := newRecipeRouter(t)
	rec := execRequest(t, router, http.MethodGet, "/api/v1/recipes?group_id="+w.flat1.ID.String(), nil, w.bobTok)
	requireStatus(t, rec, http.StatusOK)
	var list []cookedRecipe
	parseJSONResponse(t, rec, &list)
	require.Len(t, list, 1)
	require.NotNil(t, list[0].CookCount)
	assert.Equal(t, 1, *list[0].CookCount)

	// Another household Alice is in has not cooked it.
	other := readRecipe(t, w.aliceTok, "/api/v1/recipes/"+lasagne.ID.String()+"?group_id="+w.flat2.ID.String())
	require.NotNil(t, other.CookCount)
	assert.Equal(t, 0, *other.CookCount)
	assert.Nil(t, other.LastCookedAt)
}

// A planned meal is cooked at most once: cook mode and the meal plan's
// "Cooked" both naming it count one cook.
func TestRecipeCooks_PlannedMealCountsOnce(t *testing.T) {
	w := newRecipeVisWorld(t)
	curry := w.recipe(t, w.alice, "Curry", &w.flat1.ID)
	meal := &models.MealPlan{GroupID: w.flat1.ID, Date: time.Now().UTC().Truncate(24 * time.Hour), Slot: "dinner", Kind: models.MealKindRecipe, RecipeID: &curry.ID, Servings: 4}
	require.NoError(t, repositories.NewMealPlanRepo(testDB).CreateMealPlan(context.Background(), meal))

	code, first := recordCook(t, w, w.aliceTok, curry.ID, map[string]any{"id": uuid.New(), "group_id": w.flat1.ID, "meal_plan_id": meal.ID})
	require.Equal(t, http.StatusCreated, code)
	code, second := recordCook(t, w, w.bobTok, curry.ID, map[string]any{"id": uuid.New(), "group_id": w.flat1.ID, "meal_plan_id": meal.ID})
	assert.Equal(t, http.StatusOK, code)
	assert.Equal(t, first.ID, second.ID)
	require.NotNil(t, second.MealPlanID)
	assert.Equal(t, meal.ID, *second.MealPlanID)

	got := readRecipe(t, w.aliceTok, "/api/v1/recipes/"+curry.ID.String()+"?group_id="+w.flat1.ID.String())
	assert.Equal(t, 1, *got.CookCount)
}

// A meal the server does not know in that household (planned offline and
// not synced, or another household's) is not linked; the cook still counts.
func TestRecipeCooks_UnknownMealIsNotLinked(t *testing.T) {
	w := newRecipeVisWorld(t)
	stew := w.recipe(t, w.alice, "Stew", &w.flat1.ID)
	elsewhere := &models.MealPlan{GroupID: w.flat2.ID, Date: time.Now().UTC().Truncate(24 * time.Hour), Slot: "dinner", Kind: models.MealKindRecipe, RecipeID: &stew.ID, Servings: 2}
	require.NoError(t, repositories.NewMealPlanRepo(testDB).CreateMealPlan(context.Background(), elsewhere))

	for _, meal := range []uuid.UUID{uuid.New(), elsewhere.ID} {
		code, cook := recordCook(t, w, w.aliceTok, stew.ID, map[string]any{"id": uuid.New(), "group_id": w.flat1.ID, "meal_plan_id": meal})
		require.Equal(t, http.StatusCreated, code)
		assert.Nil(t, cook.MealPlanID)
	}
	got := readRecipe(t, w.aliceTok, "/api/v1/recipes/"+stew.ID.String()+"?group_id="+w.flat1.ID.String())
	assert.Equal(t, 2, *got.CookCount)
}

// Undo takes the cook back; undoing it again finds nothing.
func TestRecipeCooks_Undo(t *testing.T) {
	w := newRecipeVisWorld(t)
	soup := w.recipe(t, w.alice, "Soup", &w.flat1.ID)
	id := uuid.New()
	code, _ := recordCook(t, w, w.aliceTok, soup.ID, map[string]any{"id": id, "group_id": w.flat1.ID})
	require.Equal(t, http.StatusCreated, code)

	router, _ := newRecipeRouter(t)
	path := "/api/v1/recipes/" + soup.ID.String() + "/cooks/" + id.String()
	requireStatus(t, execRequest(t, router, http.MethodDelete, path, nil, w.bobTok), http.StatusNoContent)
	requireStatus(t, execRequest(t, router, http.MethodDelete, path, nil, w.bobTok), http.StatusNotFound)

	got := readRecipe(t, w.aliceTok, "/api/v1/recipes/"+soup.ID.String()+"?group_id="+w.flat1.ID.String())
	assert.Equal(t, 0, *got.CookCount)
	assert.Empty(t, listedCooks(t, w.aliceTok, w.flat1.ID))
}

// A private recipe's cooks are seen, recorded and undone only by those who
// can open the recipe; a household's cooks only by its members.
func TestRecipeCooks_FollowRecipeVisibility(t *testing.T) {
	w := newRecipeVisWorld(t)
	shared := w.recipe(t, w.alice, "Shared pie", &w.flat1.ID)
	private := w.recipe(t, w.alice, "Private birthday cake for Bob", nil)
	privateCook := uuid.New()
	code, _ := recordCook(t, w, w.aliceTok, private.ID, map[string]any{"id": privateCook, "group_id": w.flat1.ID})
	require.Equal(t, http.StatusCreated, code)
	code, _ = recordCook(t, w, w.aliceTok, shared.ID, map[string]any{"id": uuid.New(), "group_id": w.flat1.ID})
	require.Equal(t, http.StatusCreated, code)

	assert.ElementsMatch(t, []uuid.UUID{shared.ID, private.ID}, listedCooks(t, w.aliceTok, w.flat1.ID))
	assert.Equal(t, []uuid.UUID{shared.ID}, listedCooks(t, w.bobTok, w.flat1.ID))

	code, _ = recordCook(t, w, w.bobTok, private.ID, map[string]any{"id": uuid.New(), "group_id": w.flat1.ID})
	assert.Equal(t, http.StatusForbidden, code)
	router, _ := newRecipeRouter(t)
	rec := execRequest(t, router, http.MethodDelete, "/api/v1/recipes/"+private.ID.String()+"/cooks/"+privateCook.String(), nil, w.bobTok)
	assert.Equal(t, http.StatusNotFound, rec.Code)

	// Bob is not in Flat 2: he can neither record there nor read it.
	code, _ = recordCook(t, w, w.bobTok, shared.ID, map[string]any{"id": uuid.New(), "group_id": w.flat2.ID})
	assert.Equal(t, http.StatusForbidden, code)
	rec = execRequest(t, router, http.MethodGet, "/api/v1/recipes/cooks?group_id="+w.flat2.ID.String(), nil, w.bobTok)
	assert.Equal(t, http.StatusForbidden, rec.Code)
	rec = execRequest(t, router, http.MethodGet, "/api/v1/recipes/"+shared.ID.String()+"?group_id="+w.flat2.ID.String(), nil, w.bobTok)
	assert.Equal(t, http.StatusForbidden, rec.Code)

	// The same id reused for another recipe is refused, not merged.
	code, _ = recordCook(t, w, w.aliceTok, shared.ID, map[string]any{"id": privateCook, "group_id": w.flat1.ID})
	assert.Equal(t, http.StatusConflict, code)
}

// What a cook may say is checked: no servings out of range, no cook from the
// future, a readable since.
func TestRecipeCooks_RefusesBadInput(t *testing.T) {
	w := newRecipeVisWorld(t)
	pie := w.recipe(t, w.alice, "Pie", &w.flat1.ID)
	for name, body := range map[string]map[string]any{
		"no household":    {"id": uuid.New()},
		"zero servings":   {"id": uuid.New(), "group_id": w.flat1.ID, "servings": 0},
		"huge servings":   {"id": uuid.New(), "group_id": w.flat1.ID, "servings": 1 << 40},
		"from the future": {"id": uuid.New(), "group_id": w.flat1.ID, "cooked_at": time.Now().Add(72 * time.Hour)},
	} {
		code, _ := recordCook(t, w, w.aliceTok, pie.ID, body)
		assert.Equal(t, http.StatusBadRequest, code, name)
	}
	router, _ := newRecipeRouter(t)
	rec := execRequest(t, router, http.MethodGet, "/api/v1/recipes/cooks?group_id="+w.flat1.ID.String()+"&since=yesterday", nil, w.aliceTok)
	assert.Equal(t, http.StatusBadRequest, rec.Code)
}

// A big household (D-55): forty-one members each cooking once count 41, and
// the list reads back every one; someone who left reads nothing.
func TestRecipeCooks_BigHousehold(t *testing.T) {
	w := newRecipeVisWorld(t)
	chili := w.recipe(t, w.alice, "Chili", &w.flat1.ID)
	members := []string{w.aliceTok, w.bobTok}
	var last *models.User
	for i := 0; i < 39; i++ {
		u := createTestUser(t, fmt.Sprintf("cook%d-recipecooks@example.com", i), "password123!")
		addTestMembership(t, w.flat1.ID, u.ID, "member")
		members = append(members, generateTestToken(u.ID))
		last = u
	}
	for i, tok := range members {
		at := time.Now().UTC().Add(-time.Duration(i) * time.Hour)
		code, _ := recordCook(t, w, tok, chili.ID, map[string]any{"id": uuid.New(), "group_id": w.flat1.ID, "cooked_at": at})
		require.Equal(t, http.StatusCreated, code)
	}
	got := readRecipe(t, w.bobTok, "/api/v1/recipes/"+chili.ID.String()+"?group_id="+w.flat1.ID.String())
	assert.Equal(t, 41, *got.CookCount)
	assert.Len(t, listedCooks(t, w.bobTok, w.flat1.ID), 41)

	m, err := newTestGroupRepo().GetMembership(context.Background(), w.flat1.ID, last.ID)
	require.NoError(t, err)
	require.NoError(t, newTestGroupRepo().EndMembership(context.Background(), m.ID))
	router, _ := newRecipeRouter(t)
	rec := execRequest(t, router, http.MethodGet, "/api/v1/recipes/cooks?group_id="+w.flat1.ID.String(), nil, members[len(members)-1])
	assert.Equal(t, http.StatusForbidden, rec.Code)
	// Their cooks stay the household's.
	assert.Len(t, listedCooks(t, w.bobTok, w.flat1.ID), 41)
}
