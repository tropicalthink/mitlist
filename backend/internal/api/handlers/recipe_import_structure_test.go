package handlers

import (
	"net/http"
	"testing"

	"github.com/stretchr/testify/require"
)

type structuredIngredient struct {
	Name    string `json:"name"`
	Note    string `json:"note"`
	Section string `json:"section"`
}

type recipeTimes struct {
	ID        string `json:"id"`
	TotalTime int    `json:"total_time"`
}

// An imported recipe keeps what the import read beyond name and amount: each
// ingredient's note and group heading, and the total time. Every read returns
// them, an edit of the total keeps it, and a copy saved from a share link has
// them too.
func TestRecipe_ImportStructureSurvivesSaveEditAndCopy(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	clearTables(t)
	router, _ := newRecipeRouter(t)
	owner := createTestUser(t, "structure-owner@example.com", "Password123!")
	ownerToken := generateTestToken(owner.ID)

	rec := execRequest(t, router, http.MethodPost, "/api/v1/recipes", map[string]any{
		"title":      "Spaghetti al pomodoro",
		"servings":   2,
		"total_time": 45,
		"ingredients": []map[string]any{
			{"name": "onion", "quantity": "1", "raw_text": "1 onion, finely chopped", "note": "finely chopped", "section": "For the sauce"},
			{"name": "tomatoes", "quantity": "400", "unit": "g", "raw_text": "400 g tomatoes", "section": "For the sauce"},
			{"name": "spaghetti", "quantity": "200", "unit": "g", "raw_text": "200 g spaghetti", "section": "For the pasta"},
		},
	}, ownerToken)
	requireStatus(t, rec, http.StatusCreated)
	var created recipeTimes
	parseJSONResponse(t, rec, &created)
	require.Equal(t, 45, created.TotalTime)

	want := []structuredIngredient{
		{Name: "onion", Note: "finely chopped", Section: "For the sauce"},
		{Name: "tomatoes", Section: "For the sauce"},
		{Name: "spaghetti", Section: "For the pasta"},
	}
	ingredientsOf := func(id, token string) []structuredIngredient {
		t.Helper()
		rec := execRequest(t, router, http.MethodGet, "/api/v1/recipes/"+id+"/ingredients", nil, token)
		requireStatus(t, rec, http.StatusOK)
		var got []structuredIngredient
		parseJSONResponse(t, rec, &got)
		return got
	}
	require.Equal(t, want, ingredientsOf(created.ID, ownerToken))

	rec = execRequest(t, router, http.MethodGet, "/api/v1/recipes/"+created.ID, nil, ownerToken)
	requireStatus(t, rec, http.StatusOK)
	var read recipeTimes
	parseJSONResponse(t, rec, &read)
	require.Equal(t, 45, read.TotalTime)

	rec = execRequest(t, router, http.MethodPatch, "/api/v1/recipes/"+created.ID, map[string]any{"title": "Spaghetti"}, ownerToken)
	requireStatus(t, rec, http.StatusOK)
	rec = execRequest(t, router, http.MethodPatch, "/api/v1/recipes/"+created.ID, map[string]any{"total_time": 50}, ownerToken)
	requireStatus(t, rec, http.StatusOK)
	rec = execRequest(t, router, http.MethodGet, "/api/v1/recipes", nil, ownerToken)
	requireStatus(t, rec, http.StatusOK)
	var listed []recipeTimes
	parseJSONResponse(t, rec, &listed)
	require.Len(t, listed, 1)
	require.Equal(t, 50, listed[0].TotalTime, "an edit of the title lost the total, or the total edit did not land")

	rec = execRequest(t, router, http.MethodPost, "/api/v1/recipes/"+created.ID+"/share-link", nil, ownerToken)
	requireStatus(t, rec, http.StatusOK)
	var link struct {
		Token string `json:"token"`
	}
	parseJSONResponse(t, rec, &link)

	friend := createTestUser(t, "structure-friend@example.com", "Password123!")
	friendToken := generateTestToken(friend.ID)
	rec = execRequest(t, router, http.MethodPost, "/api/v1/shared-recipes/"+link.Token+"/save", map[string]any{"visibility": "private"}, friendToken)
	requireStatus(t, rec, http.StatusCreated)
	var copied recipeTimes
	parseJSONResponse(t, rec, &copied)
	require.NotEqual(t, created.ID, copied.ID)
	require.Equal(t, 50, copied.TotalTime)
	require.Equal(t, want, ingredientsOf(copied.ID, friendToken))
}
