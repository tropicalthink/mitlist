package handlers

import (
	"context"
	"fmt"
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

// entriesWorld is Alice and Bob's Flat 1 with a household soup recipe and a
// week where Monday is eating out, Tuesday leftovers of the soup and
// Wednesday the soup itself, planned by an app that knows kinds.
type entriesWorld struct {
	recipeVisWorld
	router              chi.Router
	soup                *models.Recipe
	monday              time.Time
	out, leftovers, pot models.MealPlan
}

func newEntriesWorld(t *testing.T) entriesWorld {
	t.Helper()
	w := entriesWorld{recipeVisWorld: newRecipeVisWorld(t)}
	w.router, _ = newMealPlanRouter(t)
	w.soup = w.recipe(t, w.alice, "Soup", &w.flat1.ID)
	now := time.Now().UTC()
	w.monday = time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, time.UTC)
	w.out = w.create(t, map[string]any{"group_id": w.flat1.ID, "date": w.day(0), "kind": "out", "note": " at Mira's "})
	w.leftovers = w.create(t, map[string]any{"group_id": w.flat1.ID, "date": w.day(1), "kind": "leftovers", "recipe_id": w.soup.ID})
	w.pot = w.create(t, map[string]any{"group_id": w.flat1.ID, "date": w.day(2), "recipe_id": w.soup.ID, "servings": 2})
	return w
}

func (w entriesWorld) day(offset int) string {
	return w.monday.AddDate(0, 0, offset).Format(time.DateOnly)
}

func (w entriesWorld) create(t *testing.T, body map[string]any) models.MealPlan {
	t.Helper()
	rec := execRequest(t, w.router, http.MethodPost, "/meal-plans", body, w.aliceTok)
	requireStatus(t, rec, http.StatusCreated)
	var plan models.MealPlan
	parseJSONResponse(t, rec, &plan)
	return plan
}

func (w entriesWorld) list(t *testing.T, query string) []map[string]any {
	t.Helper()
	rec := execRequest(t, w.router, http.MethodGet, "/meal-plans?group_id="+w.flat1.ID.String()+
		"&from="+w.day(0)+"&to="+w.day(6)+query, nil, w.bobTok)
	requireStatus(t, rec, http.StatusOK)
	var plans []map[string]any
	parseJSONResponse(t, rec, &plans)
	return plans
}

// An app from before leftovers and eating out reads every meal as a recipe
// to cook (it would put the leftovers' soup on the list again, or fail on a
// meal with no recipe), so it is never sent one; an app that asks gets them.
func TestMealPlanEntries_OnlyAppsThatAskSeeThem(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	w := newEntriesWorld(t)

	older := w.list(t, "")
	require.Len(t, older, 1)
	assert.Equal(t, w.soup.ID.String(), older[0]["recipe_id"])

	newer := w.list(t, "&include=entries")
	require.Len(t, newer, 3)
	byID := map[string]map[string]any{}
	for _, p := range newer {
		byID[p["id"].(string)] = p
	}
	out := byID[w.out.ID.String()]
	assert.Equal(t, "out", out["kind"])
	assert.Nil(t, out["recipe_id"])
	assert.Equal(t, "at Mira's", out["note"])
	left := byID[w.leftovers.ID.String()]
	assert.Equal(t, "leftovers", left["kind"])
	assert.Equal(t, w.soup.ID.String(), left["recipe_id"])
	assert.Equal(t, "recipe", byID[w.pot.ID.String()]["kind"])

	rec := execRequest(t, w.router, http.MethodGet, "/meal-plans/"+w.out.ID.String(), nil, w.bobTok)
	assert.Equal(t, http.StatusNotFound, rec.Code, "an older app cannot open eating out by id")
	rec = execRequest(t, w.router, http.MethodGet, "/meal-plans/"+w.out.ID.String()+"?include=entries", nil, w.bobTok)
	requireStatus(t, rec, http.StatusOK)
}

// A meal's kind has to fit its recipe: a recipe meal names one, eating out
// none; the note is short, and a blank one is no note.
func TestMealPlanEntries_KindFitsRecipeAndNote(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	w := newEntriesWorld(t)
	for _, body := range []map[string]any{
		{"group_id": w.flat1.ID, "date": w.day(3), "kind": "out", "recipe_id": w.soup.ID},
		{"group_id": w.flat1.ID, "date": w.day(3), "kind": "recipe"},
		{"group_id": w.flat1.ID, "date": w.day(3)},
		{"group_id": w.flat1.ID, "date": w.day(3), "kind": "takeaway"},
		{"group_id": w.flat1.ID, "date": w.day(3), "kind": "out", "note": strings.Repeat("é", models.MaxMealNoteLength+1)},
	} {
		rec := execRequest(t, w.router, http.MethodPost, "/meal-plans", body, w.aliceTok)
		assert.Equal(t, http.StatusBadRequest, rec.Code, "%v: %s", body, rec.Body.String())
	}
	long := w.create(t, map[string]any{"group_id": w.flat1.ID, "date": w.day(3), "kind": "out", "note": strings.Repeat("é", models.MaxMealNoteLength)})
	assert.Equal(t, models.MaxMealNoteLength, len([]rune(*long.Note)))
	blank := w.create(t, map[string]any{"group_id": w.flat1.ID, "date": w.day(4), "kind": "leftovers", "note": "   "})
	assert.Nil(t, blank.Note)
	assert.Nil(t, blank.RecipeID)
}

// With kind, a change sets what the meal is as a whole; without it (an older
// app changing servings) kind, recipe and note stay.
func TestMealPlanEntries_Patch(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	w := newEntriesWorld(t)
	patch := func(id uuid.UUID, body map[string]any) models.MealPlan {
		t.Helper()
		rec := execRequest(t, w.router, http.MethodPatch, "/meal-plans/"+id.String(), body, w.aliceTok)
		requireStatus(t, rec, http.StatusOK)
		var plan models.MealPlan
		parseJSONResponse(t, rec, &plan)
		return plan
	}

	got := patch(w.pot.ID, map[string]any{"kind": "out", "note": "Pizza night"})
	assert.Equal(t, models.MealKindOut, got.Kind)
	assert.Nil(t, got.RecipeID)
	assert.Equal(t, "Pizza night", *got.Note)

	got = patch(w.pot.ID, map[string]any{"note": "Pizza at Luigi's"})
	assert.Equal(t, models.MealKindOut, got.Kind)
	assert.Equal(t, "Pizza at Luigi's", *got.Note)

	got = patch(w.pot.ID, map[string]any{"kind": "recipe", "recipe_id": w.soup.ID})
	assert.Equal(t, models.MealKindRecipe, got.Kind)
	assert.Equal(t, w.soup.ID, *got.RecipeID)
	assert.Nil(t, got.Note, "a whole change leaves out what it does not send")

	got = patch(w.leftovers.ID, map[string]any{"servings": 3})
	assert.Equal(t, models.MealKindLeftovers, got.Kind)
	assert.Equal(t, w.soup.ID, *got.RecipeID)
	assert.Equal(t, 3, got.Servings)

	rec := execRequest(t, w.router, http.MethodPatch, "/meal-plans/"+w.out.ID.String(), map[string]any{"recipe_id": w.soup.ID}, w.aliceTok)
	assert.Equal(t, http.StatusBadRequest, rec.Code, "eating out gets no recipe: %s", rec.Body.String())
}

// Leftovers reuse a meal already bought for, and eating out needs nothing:
// the list from the plan holds the recipe meal's ingredients once.
func TestMealPlanEntries_ShoppingListSkipsThem(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	w := newGenerateWorld(t, models.RecipeIngredient{Name: "Carrots", Quantity: "3", Unit: "pcs"})
	router := recipeVisMealPlanRouter(nil)
	alone := w.generate(t) // the recipe meal by itself
	require.Len(t, alone, 1)
	w.list = &models.List{GroupID: w.flat1.ID, Name: "Next shop", Type: "shopping"}
	require.NoError(t, newTestListRepo().CreateList(context.Background(), w.list))
	planned := execRequest(t, router, http.MethodGet, "/api/v1/meal-plans?group_id="+w.flat1.ID.String()+"&from="+w.day+"&to="+w.day, nil, w.aliceTok)
	requireStatus(t, planned, http.StatusOK)
	var plans []models.MealPlan
	parseJSONResponse(t, planned, &plans)
	require.Len(t, plans, 1)
	for _, body := range []map[string]any{
		{"group_id": w.flat1.ID, "date": w.day, "slot": "lunch", "kind": "leftovers", "recipe_id": plans[0].RecipeID, "servings": 2},
		{"group_id": w.flat1.ID, "date": w.day, "slot": "breakfast", "kind": "out"},
	} {
		requireStatus(t, execRequest(t, router, http.MethodPost, "/api/v1/meal-plans", body, w.aliceTok), http.StatusCreated)
	}

	items := w.generate(t)
	require.Len(t, items, 1)
	assert.Equal(t, "Carrots", items[0].Name)
	assert.InDelta(t, alone[0].Quantity, items[0].Quantity, 0.001, "the leftovers' soup was counted again")

	// A week of nothing but eating out has nothing to shop for.
	day := time.Now().UTC().AddDate(0, 0, 2).Format(time.DateOnly)
	requireStatus(t, execRequest(t, router, http.MethodPost, "/api/v1/meal-plans",
		map[string]any{"group_id": w.flat1.ID, "date": day, "kind": "out"}, w.aliceTok), http.StatusCreated)
	rec := execRequest(t, router, http.MethodPost, "/api/v1/meal-plans/generate-shopping-list",
		map[string]any{"group_id": w.flat1.ID, "from": day, "to": day, "list_id": w.list.ID}, w.aliceTok)
	assert.Equal(t, http.StatusBadRequest, rec.Code, rec.Body.String())
}

// The calendar's meal events follow the same rule, and name leftovers and
// eating out; the iCal feed (read by any calendar app) has them all.
func TestMealPlanEntries_Calendar(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	w := newEntriesWorld(t)
	router, _ := newCalendarRouter(t)
	events := func(query string) []models.CalendarEvent {
		t.Helper()
		rec := execRequest(t, router, http.MethodGet, "/calendar?group_id="+w.flat1.ID.String()+"&from="+w.day(0)+"&to="+w.day(6)+query, nil, w.bobTok)
		requireStatus(t, rec, http.StatusOK)
		var body struct {
			Events []models.CalendarEvent `json:"events"`
		}
		parseJSONResponse(t, rec, &body)
		var meals []models.CalendarEvent
		for _, e := range body.Events {
			if e.Type == models.EventTypeMealPlan {
				meals = append(meals, e)
			}
		}
		return meals
	}

	older := events("")
	require.Len(t, older, 1)
	assert.Equal(t, "Soup", older[0].Title)

	titles := map[string]string{}
	for _, e := range events("&include=external,entries") {
		titles[e.MealPlan.MealPlanID.String()] = e.Title
	}
	assert.Equal(t, map[string]string{
		w.out.ID.String():       "Eating out",
		w.leftovers.ID.String(): "Leftovers: Soup",
		w.pot.ID.String():       "Soup",
	}, titles)
}

// Home's "today" follows the rule too.
func TestMealPlanEntries_HomeToday(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	w := newEntriesWorld(t)
	groupRepo, recipeRepo := newTestGroupRepo(), newTestRecipeRepo()
	home := NewHomeHandler(services.NewHomeService(
		services.NewGroupService(groupRepo, newTestUserRepo()),
		services.NewActivityService(repositories.NewActivityRepository(testDB), groupRepo),
		services.NewPinwallService(repositories.NewPinwallRepository(testDB), groupRepo),
		services.NewMealPlanService(repositories.NewMealPlanRepo(testDB), groupRepo, recipeRepo, newTestListRepo()),
		services.NewRecipeService(recipeRepo, groupRepo, newTestUserRepo()),
	))
	router := chi.NewRouter()
	router.Use(testAuthMiddleware)
	home.RegisterRoutes(router)
	today := func(query string) []models.HomeMeal {
		t.Helper()
		rec := execRequest(t, router, http.MethodGet, fmt.Sprintf("/groups/%s/home?date=%s%s", w.flat1.ID, w.day(0), query), nil, w.bobTok)
		requireStatus(t, rec, http.StatusOK)
		var snapshot models.HomeSnapshot
		parseJSONResponse(t, rec, &snapshot)
		return snapshot.TodayMeals
	}

	assert.Empty(t, today(""), "eating out is not a recipe an older app could show")
	meals := today("&include=entries")
	require.Len(t, meals, 1)
	assert.Equal(t, models.MealKindOut, meals[0].Plan.Kind)
	assert.Nil(t, meals[0].Recipe)
}

// A widget shows tonight's meal as written: eating out in its reader's
// language, with no recipe to open.
func TestMealPlanEntries_WidgetTonight(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	w := newRecipeVisWorld(t)
	router := newWidgetRouter(t)
	now := time.Now().UTC()
	today := time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, time.UTC)
	require.NoError(t, repositories.NewMealPlanRepo(testDB).CreateMealPlan(context.Background(),
		&models.MealPlan{GroupID: w.flat1.ID, Date: today, Slot: "dinner", Kind: models.MealKindOut, Servings: 2}))
	german := "de"
	require.NoError(t, newTestUserRepo().SetLanguage(context.Background(), w.bob.ID, &german))

	tonight := func(token string) map[string]any {
		t.Helper()
		rec := widgetRequest(t, router, http.MethodGet, "/api/v1/widget/snapshot", "", token, nil)
		requireStatus(t, rec, http.StatusOK)
		var snapshot struct {
			Households []struct {
				ID          uuid.UUID      `json:"id"`
				TonightMeal map[string]any `json:"tonight_meal"`
			} `json:"households"`
		}
		parseJSONResponse(t, rec, &snapshot)
		for _, household := range snapshot.Households {
			if household.ID == w.flat1.ID {
				return household.TonightMeal
			}
		}
		t.Fatal("Flat 1 is missing from the snapshot")
		return nil
	}

	assert.Equal(t, map[string]any{"title": "Eating out", "slot": "dinner"}, tonight(w.aliceTok))
	assert.Equal(t, "Auswärts essen", tonight(w.bobTok)["title"])
}

// The feed and the weekly summary read every meal: leftovers and eating out
// are counted, and the feed gives them no recipe title (every app then says
// "updated the meal plan").
func TestMealPlanEntries_FeedAndWeeklySummary(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	w := newEntriesWorld(t)
	ctx := context.Background()

	events, err := repositories.NewActivityRepository(testDB).ListActivity(ctx, w.flat1.ID, models.ActivityQuery{Limit: 20})
	require.NoError(t, err)
	titles := map[string]string{}
	for _, e := range events {
		if e.Type == models.ActivityTypeMealPlanCreated {
			titles[e.EntityId] = e.Title
		}
	}
	assert.Equal(t, map[string]string{
		w.out.ID.String():       "",
		w.leftovers.ID.String(): "",
		w.pot.ID.String():       "Soup",
	}, titles)

	svc := services.NewWeeklySummaryService(repositories.NewWeeklySummaryRepository(testDB), newTestGroupRepo())
	got, err := svc.GetWeeklySummary(ctx, w.alice, w.flat1.ID, "")
	require.NoError(t, err)
	for _, c := range got.Categories {
		if c.Category == "meals" {
			assert.Equal(t, 3, c.Count)
			return
		}
	}
	t.Fatal("no meals in the weekly summary")
}

// Deleting a recipe takes its planned meals with it, but a leftovers night is
// still a night of leftovers: it stays planned, without the recipe's name.
func TestMealPlanEntries_LeftoversOutliveTheirRecipe(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	w := newEntriesWorld(t)
	_, err := newTestRecipeRepo().DeleteRecipe(context.Background(), w.soup.ID)
	require.NoError(t, err)

	plans := w.list(t, "&include=entries")
	byID := map[string]map[string]any{}
	for _, p := range plans {
		byID[p["id"].(string)] = p
	}
	assert.NotContains(t, byID, w.pot.ID.String(), "the soup meal goes with the soup")
	left, ok := byID[w.leftovers.ID.String()]
	require.True(t, ok, "the leftovers night is still planned")
	assert.Equal(t, "leftovers", left["kind"])
	assert.Nil(t, left["recipe_id"])
	assert.Contains(t, byID, w.out.ID.String())
}
