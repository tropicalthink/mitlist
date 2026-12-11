package services

import (
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestScrapeHTMLStepsComeFromTheStructuredMethod(t *testing.T) {
	page := `<html><head><script type="application/ld+json">{
	  "@context": "https://schema.org", "@type": "Recipe", "name": "Laugen-Stiefel",
	  "recipeIngredient": ["4 Laugenstangen", "1 Ei"],
	  "recipeInstructions": [{"@type": "HowToSection", "name": "Zubereitung", "itemListElement": [
	    {"@type": "HowToStep", "text": "Die Stangen\nantauen lassen."},
	    {"@type": "HowToStep", "text": "Formen und backen."}]}]
	}</script></head><body><h1>Laugen-Stiefel</h1>
	<ol class="steps"><li>Die Stangen antauen lassen. Dann den Ofen vorheizen, eine lange Geschichte über Stiefel folgt hier, damit der Text länger ist als die Anleitung.</li>
	<li>Noch ein Absatz.</li><li>Und noch einer.</li><li>Formen und backen.</li></ol>
	<ul><li>4 Laugenstangen</li><li>1 Ei</li></ul></body></html>`

	got, err := (&RecipeScrapingService{}).scrapeHTML(page, "https://example.com/r")
	require.NoError(t, err)
	assert.Equal(t, []string{"Die Stangen antauen lassen.", "Formen und backen."},
		strings.Split(got.InstructionsMD, "\n\n"))
}
