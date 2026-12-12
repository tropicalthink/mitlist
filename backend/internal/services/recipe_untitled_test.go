package services

import (
	"context"
	"os"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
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

// A video whose caption names no dish sends no title either: the app names
// it in the reader's language instead of saving an English placeholder.
func TestRecipeClip_VideoWithoutTitleSendsNoTitle(t *testing.T) {
	dir := t.TempDir()
	caption := `{"title": "Ingredients:\n2 tbsp olive oil\n3 garlic cloves\n1 cup orzo\nMethod:\n1. Fry the garlic in the oil.\n2. Stir in the orzo and simmer.", "author_name": "examplecook"}`
	require.NoError(t, os.WriteFile(filepath.Join(dir, "caption.json"), []byte(caption), 0o600))
	net := &fakeVideoNet{t: t, dir: dir, answers: map[string]string{tiktokOEmbed: "caption.json"}}

	clip, _, err := net.reader("").importVideo(context.Background(), ttPost)

	require.NoError(t, err)
	require.Len(t, clip.Ingredients, 3)
	assert.Equal(t, "", clip.Title)
}
