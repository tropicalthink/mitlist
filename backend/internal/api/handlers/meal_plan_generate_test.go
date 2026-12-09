package handlers

import (
	"context"
	"fmt"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// generateWorld is one household (Alice's) with a shopping list and a
// recipe planned for today.
type generateWorld struct {
	recipeVisWorld
	list *models.List
	day  string
}

func newGenerateWorld(t *testing.T, ingredients ...models.RecipeIngredient) generateWorld {
	t.Helper()
	w := generateWorld{recipeVisWorld: newRecipeVisWorld(t), day: time.Now().UTC().Format("2006-01-02")}
	ctx := context.Background()
	w.list = &models.List{GroupID: w.flat1.ID, Name: "Groceries", Type: "shopping"}
	require.NoError(t, newTestListRepo().CreateList(ctx, w.list))
	w.plan(t, "dinner", ingredients...)
	return w
}

// plan adds a household recipe with these ingredients to today's slot.
func (w generateWorld) plan(t *testing.T, slot string, ingredients ...models.RecipeIngredient) {
	t.Helper()
	recipe := w.recipe(t, w.alice, fmt.Sprintf("Dish %d", time.Now().UnixNano()), &w.flat1.ID)
	for i, ing := range ingredients {
		ing.RecipeID, ing.Position = recipe.ID, i
		require.NoError(t, newTestRecipeRepo().CreateIngredient(context.Background(), &ing))
	}
	rec := execRequest(t, recipeVisMealPlanRouter(nil), http.MethodPost, "/api/v1/meal-plans",
		map[string]any{"group_id": w.flat1.ID, "date": w.day, "slot": slot, "recipe_id": recipe.ID, "servings": 2}, w.aliceTok)
	requireStatus(t, rec, http.StatusCreated)
}

func (w generateWorld) generate(t *testing.T) []models.ListItem {
	t.Helper()
	rec := execRequest(t, recipeVisMealPlanRouter(nil), http.MethodPost, "/api/v1/meal-plans/generate-shopping-list",
		map[string]any{"group_id": w.flat1.ID, "from": w.day, "to": w.day, "list_id": w.list.ID}, w.aliceTok)
	requireStatus(t, rec, http.StatusOK)
	var out struct {
		Items []models.ListItem `json:"items"`
	}
	parseJSONResponse(t, rec, &out)
	return out.Items
}

func (w generateWorld) listed(t *testing.T) []models.ListItem {
	t.Helper()
	items, err := newTestListRepo().ListItemsByList(context.Background(), w.list.ID, 10000, 0)
	require.NoError(t, err)
	return items
}

func ingredient(name, quantity, unit string) models.RecipeIngredient {
	return models.RecipeIngredient{Name: name, Quantity: quantity, Unit: unit}
}

// Ingredients join the end of the list in the recipe's order, as items added
// one by one do, instead of all taking the first place.
func TestGenerateShoppingList_AppendsInRecipeOrder(t *testing.T) {
	w := newGenerateWorld(t, ingredient("Rice", "1", "kg"), ingredient("Beans", "2", "cans"), ingredient("Limes", "3", ""))
	ctx := context.Background()
	for _, name := range []string{"Milk", "Bread"} {
		require.NoError(t, newTestListRepo().CreateItem(ctx, &models.ListItem{ListID: w.list.ID, Name: name, Quantity: 1, Position: -1}))
	}

	w.generate(t)

	var names []string
	positions := map[int]bool{}
	for _, item := range w.listed(t) {
		names = append(names, item.Name)
		positions[item.Position] = true
	}
	assert.Equal(t, []string{"Milk", "Bread", "Rice", "Beans", "Limes"}, names)
	assert.Len(t, positions, 5, "items share a position")
}

// A long-used list keeps hundreds of rows. An ingredient already waiting on
// it is not added twice, however far down the list it is.
func TestGenerateShoppingList_SeesTheWholeList(t *testing.T) {
	w := newGenerateWorld(t, ingredient("Onion", "2", ""))
	filler := make([]models.ListItem, 0, 250)
	for i := 0; i < 250; i++ {
		filler = append(filler, models.ListItem{ListID: w.list.ID, Name: fmt.Sprintf("Bought %d", i), Quantity: 1, Checked: true, Position: i})
	}
	filler = append(filler, models.ListItem{ListID: w.list.ID, Name: "onion", Quantity: 1, Position: 250})
	require.NoError(t, newTestListRepo().CreateItems(context.Background(), filler))

	w.generate(t)

	onions := 0
	for _, item := range w.listed(t) {
		if strings.EqualFold(item.Name, "onion") && !item.Checked {
			onions++
		}
	}
	assert.Equal(t, 1, onions, "the onion already on the list was added again")
}

// One bought row brought back for two recipes is brought back once.
func TestGenerateShoppingList_RestoresABoughtRowOnce(t *testing.T) {
	w := newGenerateWorld(t, ingredient("flour", "200", "g"))
	w.plan(t, "lunch", ingredient("Flour", "1", "cup"))
	require.NoError(t, newTestListRepo().CreateItem(context.Background(), &models.ListItem{ListID: w.list.ID, Name: "Flour", Quantity: 500, Unit: "g", Checked: true, Position: -1}))

	items := w.generate(t)

	seen := map[string]int{}
	for _, item := range items {
		seen[item.ID.String()]++
	}
	for id, n := range seen {
		assert.Equal(t, 1, n, "item %s returned %d times", id, n)
	}
	open := 0
	for _, item := range w.listed(t) {
		if strings.EqualFold(item.Name, "flour") && !item.Checked {
			open++
		}
	}
	assert.Equal(t, 1, open)
}
