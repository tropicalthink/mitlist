package handlers

import (
	"net/http"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// An edit sends the recipe's ingredients and steps when they changed: they
// replace the old ones, in order. An edit without them leaves them alone.
func TestRecipe_UpdateRecipeReplacesIngredientsAndSteps(t *testing.T) {
	clearTables(t)
	router, _ := newRecipeRouter(t)
	owner := createTestUser(t, "editcontent@example.com", "Password123!")
	token := generateTestToken(owner.ID)

	created := execRequest(t, router, "POST", "/api/v1/recipes", map[string]any{
		"title": "Lentil soup",
		"ingredients": []map[string]any{
			{"name": "lentils", "quantity": "200", "unit": "g", "raw_text": "200 g lentils"},
			{"name": "onion", "quantity": "1", "raw_text": "1 onion"},
		},
		"steps": []map[string]any{
			{"description": "Chop the onion."},
			{"description": "Simmer everything."},
		},
	}, token)
	requireStatus(t, created, http.StatusCreated)
	var recipe map[string]any
	parseJSONResponse(t, created, &recipe)
	path := "/api/v1/recipes/" + recipe["id"].(string)

	names := func(kind, field string) []string {
		rec := execRequest(t, router, "GET", path+"/"+kind, nil, token)
		requireStatus(t, rec, http.StatusOK)
		var rows []map[string]any
		parseJSONResponse(t, rec, &rows)
		out := make([]string, 0, len(rows))
		for _, row := range rows {
			out = append(out, row[field].(string))
		}
		return out
	}

	// A title edit alone keeps the content.
	rec := execRequest(t, router, "PATCH", path, map[string]any{"title": "Red lentil soup"}, token)
	requireStatus(t, rec, http.StatusOK)
	assert.Equal(t, []string{"lentils", "onion"}, names("ingredients", "name"))
	assert.Equal(t, []string{"Chop the onion.", "Simmer everything."}, names("steps", "description"))

	rec = execRequest(t, router, "PATCH", path, map[string]any{
		"title": "Red lentil soup",
		"ingredients": []map[string]any{
			{"name": "red lentils", "quantity": "250", "unit": "g", "raw_text": "250 g red lentils"},
			{"name": "carrot", "quantity": "2", "raw_text": "2 carrots"},
			{"name": "onion", "quantity": "1", "raw_text": "1 onion"},
		},
		"steps": []map[string]any{
			{"description": "Chop the vegetables."},
			{"description": "Simmer for 20 minutes."},
			{"description": "Blend half."},
		},
	}, token)
	requireStatus(t, rec, http.StatusOK)
	var updated map[string]any
	parseJSONResponse(t, rec, &updated)
	assert.Equal(t, "Red lentil soup", updated["title"])
	assert.Equal(t, []string{"red lentils", "carrot", "onion"}, names("ingredients", "name"))
	assert.Equal(t, []string{"250 g red lentils", "2 carrots", "1 onion"}, names("ingredients", "raw_text"))
	assert.Equal(t, []string{"Chop the vegetables.", "Simmer for 20 minutes.", "Blend half."}, names("steps", "description"))

	// An empty list clears them; steps left out stay.
	rec = execRequest(t, router, "PATCH", path, map[string]any{"ingredients": []any{}}, token)
	requireStatus(t, rec, http.StatusOK)
	assert.Empty(t, names("ingredients", "name"))
	assert.Len(t, names("steps", "description"), 3)

	// Someone else cannot rewrite it.
	other := createTestUser(t, "editcontent-other@example.com", "Password123!")
	rec = execRequest(t, router, "PATCH", path, map[string]any{
		"steps": []map[string]any{{"description": "Throw it away."}},
	}, generateTestToken(other.ID))
	require.NotEqual(t, http.StatusOK, rec.Code)
	assert.Len(t, names("steps", "description"), 3)
}
