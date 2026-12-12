package services

import (
	"testing"

	"github.com/stretchr/testify/assert"
)

// A page without a title sends no title, so the app names the recipe after
// the site in the reader's language. An English placeholder used to be sent
// as the title, and the app saved it as written in every language.
func TestRecipeClip_PageWithoutTitleSendsNoTitle(t *testing.T) {
	doc := mustParseDoc(t, `<html><body><ul><li>1 egg</li></ul></body></html>`)
	assert.Equal(t, "", extractTitleHeuristic(doc), "heuristic")

	structured := convertStructuredData(map[string]any{
		"@type":            "Recipe",
		"recipeIngredient": []any{"1 egg"},
	}, "https://example.com/r")
	assert.Equal(t, "", structured.Title, "structured data")

	merged := mergeTierResults([]tierResult{
		{Name: "jsonld", R: structured},
		{Name: "heuristic", R: RecipeClipResponse{Title: extractTitleHeuristic(doc), InstructionsMD: "Fry it."}},
	})
	assert.Equal(t, "", merged.Title, "merged")
}
