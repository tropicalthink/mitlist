package services

import (
	"strings"
	"testing"

	"github.com/PuerkitoBio/goquery"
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

func TestCleanRecipeTitle(t *testing.T) {
	cases := []struct{ name, head, title, want string }{
		{"author suffix", "<h1>Laugen-Stiefel</h1>", "Laugen-Stiefel von felix_scheel_1", "Laugen-Stiefel"},
		{"word before", "<h1>Mini clafoutis aux poires</h1>", "Recette Mini clafoutis aux poires", "Mini clafoutis aux poires"},
		{"site name", "<meta property=\"og:site_name\" content=\"Culy\"><h1>Something else entirely</h1>", "Rucola-spinaziesoep - Culy", "Rucola-spinaziesoep"},
		{"dash kinds", "<h1>Baklava de Pistacho – Postre Turco</h1>", "Baklava de Pistacho - Postre Turco - Javi Recetas", "Baklava de Pistacho – Postre Turco"},
		{"heading longer keeps title", "<h1>Spaghetti carbonara like in Rome</h1>", "Spaghetti carbonara", "Spaghetti carbonara"},
	}
	for _, c := range cases {
		doc, err := goquery.NewDocumentFromReader(strings.NewReader("<html><head>" + c.head + "</head></html>"))
		require.NoError(t, err)
		assert.Equal(t, c.want, cleanRecipeTitle(doc, c.title), c.name)
	}
}

func TestScrapeHTMLKeepsTheTotalTimeWithoutInventingASplit(t *testing.T) {
	page := `<html><head><script type="application/ld+json">{"@type": "Recipe", "name": "Stew",
	  "recipeIngredient": ["1 onion"], "recipeInstructions": "Cook it.", "totalTime": "PT1H30M"}</script></head><body></body></html>`
	got, err := (&RecipeScrapingService{}).scrapeHTML(page, "https://example.com/r")
	require.NoError(t, err)
	assert.Nil(t, got.PrepTimeMinutes)
	assert.Nil(t, got.CookTimeMinutes)
	require.NotNil(t, got.TotalMinutes)
	assert.Equal(t, 90, *got.TotalMinutes)
}
