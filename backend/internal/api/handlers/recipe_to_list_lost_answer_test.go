package handlers

import (
	"context"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/trip"
)

type recipeToListWorld struct {
	listOpsFixture
	router http.Handler
	recipe uuid.UUID
}

// newRecipeToListWorld is a list with an open "onion" (1, someone's note) and
// a ticked "Milk" (4 l), and a recipe of 2 Onion, 1 l milk, 3 Eggs and 1 more
// "eggs".
func newRecipeToListWorld(t *testing.T) recipeToListWorld {
	t.Helper()
	ctx := context.Background()
	w := recipeToListWorld{listOpsFixture: newListOpsFixture(t, "recipe-to-list@example.com"), recipe: uuid.New()}

	h := NewRecipeHandler(services.NewRecipeService(newTestRecipeRepo(), newTestGroupRepo(), newTestUserRepo()),
		services.NewRecipeScrapingService(), services.NewListService(newTestListRepo(), newTestGroupRepo()))
	r := chi.NewRouter()
	r.Use(testAuthMiddleware)
	r.Route("/api/v1", func(r chi.Router) {
		r.Use(middleware.Idempotency(trip.New(testDB)))
		h.RegisterRoutes(r)
	})
	w.router = r

	now := time.Now().UTC()
	recipes := newTestRecipeRepo()
	require.NoError(t, recipes.CreateRecipe(ctx, &models.Recipe{ID: w.recipe, UserID: w.user.ID, Title: "Pancakes", Servings: 2, CreatedAt: now, UpdatedAt: now}))
	for i, ing := range []models.RecipeIngredient{
		{Name: "Onion", Quantity: "2"}, {Name: "milk", Quantity: "1", Unit: "L"}, {Name: "Eggs", Quantity: "3"}, {Name: "eggs", Quantity: "1"},
	} {
		ing.ID, ing.RecipeID, ing.Position = uuid.New(), w.recipe, i
		require.NoError(t, recipes.CreateIngredient(ctx, &ing))
	}
	for i, item := range []models.ListItem{
		{Name: "onion", Quantity: 1, Note: "the red ones"}, {Name: "Milk", Quantity: 4, Unit: "l", Checked: true},
	} {
		item.ListID, item.AddedBy, item.Position = w.listID, &w.user.ID, i
		require.NoError(t, newTestListRepo().CreateItem(ctx, &item))
	}
	return w
}

func (w recipeToListWorld) send(t *testing.T, path, key string) []models.ListItem {
	t.Helper()
	req := buildRequest(t, http.MethodPost, "/api/v1/recipes/"+w.recipe.String()+"/"+path, map[string]any{"list_id": w.listID.String()}, w.token)
	req.Header.Set("Idempotency-Key", key)
	rec := httptest.NewRecorder()
	w.router.ServeHTTP(rec, req)
	requireStatus(t, rec, http.StatusOK)
	var resp struct {
		Added []models.ListItem `json:"added"`
	}
	parseJSONResponse(t, rec, &resp)
	return resp.Added
}

// lines is every line of the list, deleted ones too: name to amount.
func (w recipeToListWorld) lines(t *testing.T) map[string]float64 {
	t.Helper()
	rows, err := testDB.Query(context.Background(), "SELECT name, quantity FROM list_items WHERE list_id = $1", w.listID)
	require.NoError(t, err)
	defer rows.Close()
	lines, n := map[string]float64{}, 0
	for rows.Next() {
		var name string
		var quantity float64
		require.NoError(t, rows.Scan(&name, &quantity))
		lines[name] = quantity
		n++
	}
	require.NoError(t, rows.Err())
	assert.Len(t, lines, n, "two lines of one name")
	return lines
}

// A recipe's amounts go onto the open line of that name (whose note stays),
// open a line ticked off last time again with the new amount alone, and make a
// line for the rest, one for an ingredient the recipe names twice.
func TestRecipeToList_MergesIntoTheList(t *testing.T) {
	w := newRecipeToListWorld(t)
	added := w.send(t, "add-to-list", "only")
	require.Len(t, added, 4)
	assert.Equal(t, "the red ones", added[0].Note)
	assert.False(t, added[1].Checked)
	assert.Equal(t, added[2].ID, added[3].ID)
	assert.Equal(t, map[string]float64{"onion": 3, "Milk": 1, "Eggs": 4}, w.lines(t))
	assert.Len(t, w.send(t, "add-to-list", "another"), 4)
	assert.Equal(t, map[string]float64{"onion": 5, "Milk": 2, "Eggs": 8}, w.lines(t))
}

// The server saved a recipe's amounts and died before it answered: the phone
// sends the request again and every amount still counts once, also when the
// lines were ticked off or deleted in between.
func TestRecipeToList_LostAnswerCountsOnce(t *testing.T) {
	for _, path := range []string{"add-to-list", "add-missing-to-list"} {
		for between, change := range map[string]string{
			"nothing": "", "ticked": "checked = true", "deleted": "deleted_at = now()",
		} {
			t.Run(path+" "+between, func(t *testing.T) {
				w := newRecipeToListWorld(t)
				first := w.send(t, path, "only")
				saved := w.lines(t)
				loseAnswer(t, "only")
				if change != "" {
					_, err := testDB.Exec(context.Background(), "UPDATE list_items SET "+change+" WHERE list_id = $1", w.listID)
					require.NoError(t, err)
				}
				again := w.send(t, path, "only")
				assert.Equal(t, saved, w.lines(t))
				if path == "add-to-list" {
					require.Len(t, again, len(first))
					for i := range first {
						assert.Equal(t, first[i].ID, again[i].ID)
					}
				}
				var open int
				require.NoError(t, testDB.QueryRow(context.Background(),
					"SELECT count(*) FROM list_items WHERE list_id = $1 AND NOT checked AND deleted_at IS NULL", w.listID).Scan(&open))
				assert.Equal(t, map[string]int{"nothing": 3, "ticked": 0, "deleted": 0}[between], open)
			})
		}
	}
}

// One amount that cannot be saved refuses the whole recipe.
func TestRecipeToList_AllOrNothing(t *testing.T) {
	w := newRecipeToListWorld(t)
	before := w.lines(t)
	svc := services.NewListService(newTestListRepo(), newTestGroupRepo())
	_, err := svc.AddItemsBatch(context.Background(), w.user, w.listID, []services.ListItemAmountInput{
		{Name: "Onion", Amount: 1}, {Name: "Salt", Amount: 1e12},
	})
	require.Error(t, err)
	assert.Equal(t, before, w.lines(t))
}

// Recipes that name the same ingredients in another order, added together,
// wait for each other and all count.
func TestRecipeToList_TogetherInAnyOrder(t *testing.T) {
	w := newRecipeToListWorld(t)
	svc := services.NewListService(newTestListRepo(), newTestGroupRepo())
	onion, eggs := services.ListItemAmountInput{Name: "Onion", Amount: 1}, services.ListItemAmountInput{Name: "eggs", Amount: 1}
	const n = 12
	errs := make([]error, n)
	var wg sync.WaitGroup
	for i := range n {
		wg.Add(1)
		go func() {
			defer wg.Done()
			inputs := []services.ListItemAmountInput{onion, eggs}
			if i%2 == 1 {
				inputs = []services.ListItemAmountInput{eggs, onion}
			}
			_, errs[i] = svc.AddItemsBatch(context.Background(), w.user, w.listID, inputs)
		}()
	}
	wg.Wait()
	for _, err := range errs {
		require.NoError(t, err)
	}
	total := 0.0
	for name, quantity := range w.lines(t) {
		if name != "Milk" {
			total += quantity
		}
	}
	assert.Equal(t, float64(1+2*n), total)
}
