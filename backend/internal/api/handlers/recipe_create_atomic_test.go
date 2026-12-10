package handlers

import (
	"context"
	"net/http"
	"testing"

	"github.com/stretchr/testify/require"
)

// A recipe whose content cannot be stored is not left behind half written:
// the recipe, its ingredients and its steps are one write.
func TestRecipe_CreateIsAllOrNothing(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	clearTables(t)
	router, _ := newRecipeRouter(t)
	user := createTestUser(t, "recipe-atomic@example.com", "Password123!")
	token := generateTestToken(user.ID)

	body := map[string]any{
		"title":       "Pasta",
		"servings":    2,
		"ingredients": []map[string]any{{"name": "flour", "quantity": "200", "unit": "g"}},
		// Postgres refuses a NUL byte in text, so this step cannot be stored.
		"steps": []map[string]any{{"description": "mix\x00well"}},
	}
	rec := execRequest(t, router, http.MethodPost, "/api/v1/recipes", body, token)
	require.GreaterOrEqual(t, rec.Code, 400, rec.Body.String())

	var recipes, ingredients int
	require.NoError(t, testDB.QueryRow(context.Background(), `SELECT count(*) FROM recipes WHERE user_id = $1`, user.ID).Scan(&recipes))
	require.NoError(t, testDB.QueryRow(context.Background(), `SELECT count(*) FROM recipe_ingredients`).Scan(&ingredients))
	require.Zero(t, recipes, "a failed create left its recipe behind")
	require.Zero(t, ingredients, "a failed create left its ingredients behind")

	body["steps"] = []map[string]any{{"description": "mix well"}}
	rec = execRequest(t, router, http.MethodPost, "/api/v1/recipes", body, token)
	requireStatus(t, rec, http.StatusCreated)
	require.NoError(t, testDB.QueryRow(context.Background(), `SELECT count(*) FROM recipe_ingredients`).Scan(&ingredients))
	require.Equal(t, 1, ingredients)
}
