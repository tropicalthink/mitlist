package services

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Small pages we wrote ourselves (testdata/recipes/own), one per way a page
// carries its recipe: JSON-LD, microdata, RDFa, app state, a recipe-card
// plugin's markup, and plain headings and lists. They keep every parser tier
// under test without the saved third-party pages, which live outside the repo
// (see TestRecipeCorpus).
func TestRecipeOwnPages(t *testing.T) {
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
		{"jsonld.html", "Weeknight lentil soup", 5,
			line{raw: "1 large onion, finely chopped", name: "onion", note: "large, finely chopped", qty: 1}, 3},
		{"microdata.html", "Kartoffelsalat", 3,
			line{raw: "2 EL Essig", name: "Essig", unitCode: "tbsp", qty: 2}, 2},
		{"rdfa.html", "Vinaigrette maison", 3,
			line{raw: "1 c. à café de moutarde", name: "moutarde", unitCode: "tsp", qty: 1}, 2},
		{"nextjs.html", "Tortilla de patatas", 4,
			line{raw: "100 ml de aceite de oliva", name: "aceite de oliva", unitCode: "ml", qty: 100}, 3},
		{"wprm.html", "Shortcrust apple pie", 4,
			line{raw: "125 g unsalted butter cubed", name: "unsalted butter", unitCode: "g", note: "cubed", section: "For the pastry", qty: 125}, 3},
		{"plain.html", "Pannenkoeken", 4,
			line{raw: "500 ml melk", name: "melk", unitCode: "ml", qty: 500}, 3},
	}
	svc := &RecipeScrapingService{}
	for _, tc := range cases {
		t.Run(tc.file, func(t *testing.T) {
			page, err := os.ReadFile(filepath.Join("testdata", "recipes", "own", tc.file))
			require.NoError(t, err)
			got, err := svc.scrapeHTML(string(page), "https://example.com/"+tc.file)
			require.NoError(t, err)
			assert.Equal(t, tc.title, got.Title)
			assert.Len(t, got.Ingredients, tc.ingredients)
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
			steps := 0
			for _, s := range strings.Split(got.InstructionsMD, "\n\n") {
				if strings.TrimSpace(s) != "" {
					steps++
				}
			}
			assert.Equal(t, tc.steps, steps, got.InstructionsMD)
		})
	}
}
