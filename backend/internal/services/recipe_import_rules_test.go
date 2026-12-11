package services

import (
	"strconv"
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

func recipePage(name string, lines []string, body string) string {
	quoted := make([]string, len(lines))
	for i, l := range lines {
		quoted[i] = strconv.Quote(l)
	}
	return `<html><head><script type="application/ld+json">{"@type": "Recipe", "name": ` + strconv.Quote(name) +
		`, "recipeIngredient": [` + strings.Join(quoted, ", ") + `], "recipeInstructions": "Mix and bake."}</script></head><body><h1>` +
		name + `</h1>` + body + `</body></html>`
}

func sectionsOf(ings []RecipeClipIngredient) []string {
	out := make([]string, len(ings))
	for i, ing := range ings {
		out[i] = ing.Section
	}
	return out
}

func TestScrapeHTMLReadsIngredientGroupsFromThePage(t *testing.T) {
	cases := []struct {
		name, page string
		want       []string
	}{
		{"headings over lists", recipePage("Cinnamon rolls", []string{"2 cups flour", "1 tsp salt", "1/2 cup sugar", "2 tbsp water"},
			`<h2>Ingredients</h2><h4>For the dough</h4><ul><li>2 cups flour</li><li>1 tsp salt</li></ul>
			<h4>For the glaze</h4><ul><li>1/2 cup sugar</li><li>2 tbsp water</li></ul>`),
			[]string{"For the dough", "For the dough", "For the glaze", "For the glaze"}},
		{"label rows after a servings control", recipePage("Käsekuchen", []string{"250 g Mehl", "1 Prise Salz", "200 ml Sahne"},
			`<h2>Zutaten</h2><div><button>-</button><input value="4"><span>Portionen</span><button>+</button></div>
			<div><div class="lead">Für den Teig</div><div class="row"><div>250 g</div><div>Mehl</div></div><div class="row"><div>1 Prise</div><div>Salz</div></div></div>
			<div><div class="lead">Für die Füllung</div><div class="row"><div>200 ml</div><div>Sahne</div></div></div>`),
			[]string{"Für den Teig", "Für den Teig", "Für die Füllung"}},
		{"the recipe's name after the ingredients word heads the whole list", recipePage("Lasagne bolognese", []string{"500 g gehakt", "1 ui", "50 g boter"},
			`<h2>Ingrediënten: Lasagne bolognese</h2><ul><li>500 g gehakt</li><li>1 ui</li></ul><h3>Bechamelsaus</h3><ul><li>50 g boter</li></ul>`),
			[]string{"", "", "Bechamelsaus"}},
		{"a linked card title is no heading; a bold label is", recipePage("Croquetas", []string{"3 huevos", "1 cebolla", "Perejil"},
			`<a href="/otra"><h6>Croquetas de jamón</h6></a><ul><li>3 huevos</li><li>1 cebolla</li></ul><p><strong>Para servir</strong></p><ul><li>Perejil</li></ul>`),
			[]string{"", "", "Para servir"}},
		{"a yield heading names no group", recipePage("Tarte", []string{"200 g de farine", "1 œuf"},
			`<h3>Pour 6 personnes</h3><ul><li>200 g de farine</li><li>1 œuf</li></ul>`),
			[]string{"", ""}},
	}
	for _, c := range cases {
		got, err := (&RecipeScrapingService{}).scrapeHTML(c.page, "https://example.com/r")
		require.NoError(t, err, c.name)
		assert.Equal(t, c.want, sectionsOf(got.Ingredients), c.name)
	}
}

func TestScrapeHTMLTurnsGroupNamesAmongTheLinesIntoSections(t *testing.T) {
	page := recipePage("Tarte aux pommes", []string{"Pour la pâte :", "200 g de farine", "1 œuf", "Pour la garniture :", "4 pommes"}, "")
	got, err := (&RecipeScrapingService{}).scrapeHTML(page, "https://example.com/r")
	require.NoError(t, err)
	assert.Equal(t, []string{"200 g de farine", "1 œuf", "4 pommes"}, rawLines(got.Ingredients))
	assert.Equal(t, []string{"Pour la pâte", "Pour la pâte", "Pour la garniture"}, sectionsOf(got.Ingredients))
}
