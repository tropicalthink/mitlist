package handlers

import (
	"context"
	"net/http"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Migration 000012 added rating_value and rating_count without a default, so
// a recipe saved before then, or written by anything other than CreateRecipe,
// has no rating. Listing and opening such a recipe still works and reports
// the missing rating as 0, as the API does for a recipe nobody rated.
func TestRecipeWithoutRating_ListsAndOpens(t *testing.T) {
	w := newRecipeVisWorld(t)
	stew := w.recipe(t, w.alice, "Grandma stew from before ratings", &w.flat1.ID)
	_, err := testDB.Exec(context.Background(), "UPDATE recipes SET rating_value = NULL, rating_count = NULL WHERE id = $1", stew.ID)
	require.NoError(t, err)
	router, _ := newRecipeRouter(t)

	rec := execRequest(t, router, http.MethodGet, "/api/v1/recipes?group_id="+w.flat1.ID.String(), nil, w.bobTok)
	requireStatus(t, rec, http.StatusOK)
	assert.Contains(t, rec.Body.String(), stew.Title)

	rec = execRequest(t, router, http.MethodGet, "/api/v1/recipes/"+stew.ID.String(), nil, w.bobTok)
	requireStatus(t, rec, http.StatusOK)
	var got struct {
		Title       string  `json:"title"`
		RatingValue float64 `json:"rating_value"`
		RatingCount int     `json:"rating_count"`
	}
	parseJSONResponse(t, rec, &got)
	assert.Equal(t, stew.Title, got.Title)
	assert.Zero(t, got.RatingValue)
	assert.Zero(t, got.RatingCount)
}
