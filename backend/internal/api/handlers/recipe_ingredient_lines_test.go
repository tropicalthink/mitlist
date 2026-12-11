package handlers

import (
	"net/http"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// recipeIngredientRows reads a recipe's ingredients back through the API.
func recipeIngredientRows(t *testing.T, router http.Handler, path, token string) []map[string]any {
	t.Helper()
	rec := execRequest(t, router, "GET", path+"/ingredients", nil, token)
	requireStatus(t, rec, http.StatusOK)
	var rows []map[string]any
	parseJSONResponse(t, rec, &rows)
	return rows
}

// A line typed into the recipe form arrives as its words alone. The server
// reads it with the reader imports use, so "2 red onions" is 2 of "red
// onions", on create and when an edit replaces the ingredients. A line sent
// already read is kept as sent.
func TestRecipe_TypedIngredientLinesAreRead(t *testing.T) {
	clearTables(t)
	router, _ := newRecipeRouter(t)
	owner := createTestUser(t, "typedlines@example.com", "Password123!")
	token := generateTestToken(owner.ID)

	created := execRequest(t, router, "POST", "/api/v1/recipes", map[string]any{
		"title": "Salsa",
		"ingredients": []map[string]any{
			{"raw_text": "2 red onions"},
			{"raw_text": "2 EL Olivenöl"},
			{"name": "lime", "quantity": "1", "raw_text": "1 lime"},
		},
	}, token)
	requireStatus(t, created, http.StatusCreated)
	var recipe map[string]any
	parseJSONResponse(t, created, &recipe)
	path := "/api/v1/recipes/" + recipe["id"].(string)

	rows := recipeIngredientRows(t, router, path, token)
	require.Len(t, rows, 3)
	assert.Equal(t, "red onions", rows[0]["name"])
	assert.Equal(t, "2", rows[0]["quantity"])
	assert.Equal(t, "", rows[0]["unit"])
	assert.Equal(t, "2 red onions", rows[0]["raw_text"])
	assert.Equal(t, "Olivenöl", rows[1]["name"])
	assert.Equal(t, "2", rows[1]["quantity"])
	assert.Equal(t, "EL", rows[1]["unit"])
	assert.Equal(t, "lime", rows[2]["name"])

	rec := execRequest(t, router, "PATCH", path, map[string]any{
		"ingredients": []map[string]any{
			{"raw_text": "3 cloves garlic, minced", "section": "For the salsa"},
		},
	}, token)
	requireStatus(t, rec, http.StatusOK)
	rows = recipeIngredientRows(t, router, path, token)
	require.Len(t, rows, 1)
	assert.Equal(t, "garlic", rows[0]["name"])
	assert.Equal(t, "3", rows[0]["quantity"])
	assert.Equal(t, "minced", rows[0]["note"])
	assert.Equal(t, "For the salsa", rows[0]["section"])
}

// An ingredient's note and group heading come back as sent: on create, and
// when an edit replaces the ingredients.
func TestRecipe_NoteAndSectionSurviveCreateAndEdit(t *testing.T) {
	clearTables(t)
	router, _ := newRecipeRouter(t)
	owner := createTestUser(t, "notesection@example.com", "Password123!")
	token := generateTestToken(owner.ID)

	created := execRequest(t, router, "POST", "/api/v1/recipes", map[string]any{
		"title": "Pasta",
		"ingredients": []map[string]any{
			{"name": "onion", "quantity": "1", "raw_text": "1 onion, finely chopped", "note": "finely chopped", "section": "For the sauce"},
			{"name": "spaghetti", "quantity": "200", "unit": "g", "raw_text": "200 g spaghetti", "section": "For the pasta"},
		},
	}, token)
	requireStatus(t, created, http.StatusCreated)
	var recipe map[string]any
	parseJSONResponse(t, created, &recipe)
	path := "/api/v1/recipes/" + recipe["id"].(string)

	field := func(rows []map[string]any, key string) []any {
		out := make([]any, 0, len(rows))
		for _, row := range rows {
			out = append(out, row[key])
		}
		return out
	}
	rows := recipeIngredientRows(t, router, path, token)
	assert.Equal(t, []any{"finely chopped", ""}, field(rows, "note"))
	assert.Equal(t, []any{"For the sauce", "For the pasta"}, field(rows, "section"))

	rec := execRequest(t, router, "PATCH", path, map[string]any{
		"ingredients": []map[string]any{
			{"name": "onion", "quantity": "1", "raw_text": "1 onion, finely chopped", "note": "finely chopped", "section": "For the sauce"},
			{"name": "basil", "raw_text": "basil", "section": "For the sauce"},
			{"name": "spaghetti", "quantity": "200", "unit": "g", "raw_text": "200 g spaghetti", "section": "For the pasta"},
		},
	}, token)
	requireStatus(t, rec, http.StatusOK)
	rows = recipeIngredientRows(t, router, path, token)
	assert.Equal(t, []any{"onion", "basil", "spaghetti"}, field(rows, "name"))
	assert.Equal(t, []any{"finely chopped", "", ""}, field(rows, "note"))
	assert.Equal(t, []any{"For the sauce", "For the sauce", "For the pasta"}, field(rows, "section"))
}
