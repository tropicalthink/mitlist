package services

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Captions we wrote ourselves (testdata/recipes/own/captions), in the ways a
// recipe arrives as text: a TikTok caption whose line breaks were lost, a
// pasted recipe with groups, a YouTube description, and a caption with no
// recipe in it. They keep ParseRecipeText under test without the saved
// third-party captions, which live outside the repo (TestRecipeCaptionCorpus).
func TestRecipeOwnCaptions(t *testing.T) {
	type line struct {
		raw, name, unitCode, note, section string
		qty                                float64
	}
	cases := []struct {
		file, title string
		ingredients int
		check       line
		steps       int
	}{
		{"tiktok-en.txt", "Crispy chickpea bowl", 5,
			line{raw: "1 can chickpeas, drained", name: "chickpeas", unitCode: "can", note: "drained", qty: 1}, 3},
		{"paste-de.txt", "Apfelpfannkuchen", 6,
			line{raw: "2 EL Butter", name: "Butter", unitCode: "tbsp", section: "Außerdem", qty: 2}, 3},
		{"youtube-fr.txt", "Une soupe de potiron toute douce pour l'automne", 5,
			line{raw: "75 cl de bouillon de légumes", name: "bouillon de légumes", unitCode: "cl", qty: 75}, 3},
	}
	for _, tc := range cases {
		t.Run(tc.file, func(t *testing.T) {
			text, err := os.ReadFile(filepath.Join("testdata", "recipes", "own", "captions", tc.file))
			require.NoError(t, err)
			got, err := ParseRecipeText(string(text))
			require.NoError(t, err)
			assert.Equal(t, tc.title, got.Title)
			assert.Len(t, got.Ingredients, tc.ingredients, "%+v", got.Ingredients)
			var found *RecipeClipIngredient
			for i := range got.Ingredients {
				if got.Ingredients[i].RawText == tc.check.raw {
					found = &got.Ingredients[i]
				}
			}
			require.NotNil(t, found, "line %q among %+v", tc.check.raw, got.Ingredients)
			assert.Equal(t, tc.check.name, found.Name)
			assert.Equal(t, tc.check.unitCode, found.UnitCode)
			assert.Equal(t, tc.check.note, found.Note)
			assert.Equal(t, tc.check.section, found.Section)
			assert.InDelta(t, tc.check.qty, found.Quantity, 0.001)
			// The reader writes one step per line.
			steps := 0
			for _, s := range strings.Split(got.InstructionsMD, "\n") {
				if strings.TrimSpace(s) != "" {
					steps++
				}
			}
			assert.Equal(t, tc.steps, steps, got.InstructionsMD)
		})
	}

	text, err := os.ReadFile(filepath.Join("testdata", "recipes", "own", "captions", "no-recipe-en.txt"))
	require.NoError(t, err)
	if _, err := ParseRecipeText(string(text)); !errors.Is(err, ErrNoRecipeInText) {
		t.Errorf("no-recipe-en.txt: %v, want ErrNoRecipeInText", err)
	}
}
