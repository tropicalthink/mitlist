package handlers

import (
	"encoding/json"
	"net/http"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/services"
)

func TestClipRecipeReadsPastedText(t *testing.T) {
	router, _ := newRecipeRouter(t)
	user := createTestUser(t, "clip-text@example.com", "Password123!")
	token := generateTestToken(user.ID)

	body := map[string]any{
		"url":  "https://www.tiktok.com/@cook/video/7460496337373596970",
		"text": "Brot 🍞\nZutaten:\n500 g Mehl\n350 ml Wasser\n1 EL Salz\n\nZubereitung:\n1. Alles verkneten.\n2. Bei 220 °C 40 Minuten backen.\n#brot",
	}
	rec := execRequest(t, router, http.MethodPost, "/api/v1/recipes/clip", body, token)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	var clip services.RecipeClipResponse
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &clip))
	require.Equal(t, "Brot", clip.Title)
	require.Len(t, clip.Ingredients, 3)
	require.Equal(t, "Mehl", clip.Ingredients[0].Name)
	require.Equal(t, "Alles verkneten.\nBei 220 °C 40 Minuten backen.", clip.InstructionsMD)
	require.Equal(t, body["url"], clip.SourceURL)

	rec = execRequest(t, router, http.MethodPost, "/api/v1/recipes/clip", map[string]any{"text": "Best pasta ever 😍 #pasta #fyp"}, token)
	require.Equal(t, http.StatusBadRequest, rec.Code, rec.Body.String())
	var refusal struct{ Error, Field string }
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &refusal))
	require.Equal(t, "validation_error", refusal.Error)
	require.Equal(t, "text", refusal.Field)
}

// Pasted text that names no dish sends no title: the app names the recipe in
// the reader's language ("Imported recipe") instead of saving an English
// placeholder.
func TestClipRecipePastedTextWithoutTitleSendsNoTitle(t *testing.T) {
	router, _ := newRecipeRouter(t)
	user := createTestUser(t, "clip-untitled@example.com", "Password123!")
	token := generateTestToken(user.ID)

	body := map[string]any{"text": "Zutaten:\n500 g Mehl\n350 ml Wasser\n1 EL Salz\n\nZubereitung:\n1. Alles verkneten.\n2. Bei 220 °C 40 Minuten backen."}
	rec := execRequest(t, router, http.MethodPost, "/api/v1/recipes/clip", body, token)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	var clip services.RecipeClipResponse
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &clip))
	require.Len(t, clip.Ingredients, 3)
	require.Equal(t, "", clip.Title)
}
