package services

import (
	"context"
	"encoding/json"
	"fmt"
	"strconv"
	"strings"
	"testing"
	"time"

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

func TestScrapeHTMLReadsAPageWithoutStructuredDataByItsHeadings(t *testing.T) {
	cases := []struct {
		name, body string
		lines      []string
		sections   []string
		steps      []string
	}{
		{"es: groups under a bold label, steps in subsections",
			`<h3>Ingredientes</h3><ul><li>1 berenjena grande</li><li>300 g de leche</li></ul>
			<p><strong>Para empanar</strong></p><ul><li>2 huevos</li><li>Pan rallado</li></ul>
			<h2>Cómo hacer croquetas de berenjena</h2><h3>Preparamos la berenjena</h3><p>Una introducción a esta parte de la receta.</p>
			<ul><li>Pelamos la berenjena</li><li>Reservamos</li></ul><h3>Freímos</h3><ul><li>Freímos las croquetas por tandas</li></ul>
			<h2>Cómo acompañar las croquetas</h2><ul><li>Con una ensalada verde de la huerta</li></ul>`,
			[]string{"1 berenjena grande", "300 g de leche", "2 huevos", "Pan rallado"},
			[]string{"", "", "Para empanar", "Para empanar"},
			[]string{"Pelamos la berenjena", "Reservamos", "Freímos las croquetas por tandas"}},
		{"nl: bold labels, the method as paragraphs, the post's tags left out",
			`<p><strong>Benodigdheden:</strong></p><ul><li>2 pitabroodjes</li><li>50 gram kip</li></ul>
			<p><strong>Bereidingswijze:</strong></p><p>Snijd de pitabroodjes doormidden en beleg ze met de kip.</p>
			<p>Leg ze vijf minuten onder de grill.</p><ul><li>Lunch</li></ul><h2>Onze kookboeken</h2><p>Bestel ze nu in de winkel.</p>`,
			[]string{"2 pitabroodjes", "50 gram kip"}, []string{"", ""},
			[]string{"Snijd de pitabroodjes doormidden en beleg ze met de kip.", "Leg ze vijf minuten onder de grill."}},
		{"de: the method ends at the tips",
			`<h2>Zutaten</h2><ul><li>250 g Mehl</li><li>2 Eier</li></ul><h2>Zubereitung</h2>
			<ol><li>Mehl und Eier verrühren.</li><li>Den Teig backen.</li></ol><h3>Tipps</h3><ul><li>Mit Puderzucker bestäuben und warm servieren.</li></ul>`,
			[]string{"250 g Mehl", "2 Eier"}, []string{"", ""},
			[]string{"Mehl und Eier verrühren.", "Den Teig backen."}},
		{"fr: a method heading over the ingredients too is the recipe's",
			`<h2>Comment faire une tarte</h2><h2>Ingrédients</h2><ul><li>200 g de farine</li><li>3 pommes</li></ul>
			<h2>Préparation</h2><ol><li>Étaler la pâte dans le moule.</li><li>Ajouter les pommes et cuire.</li></ol>`,
			[]string{"200 g de farine", "3 pommes"}, []string{"", ""},
			[]string{"Étaler la pâte dans le moule.", "Ajouter les pommes et cuire."}},
		{"en: with no method heading, the steps follow the ingredients",
			`<h2>Gingerbread cookies</h2><h3>Ingredients</h3><ul><li>4 cups flour</li><li>1 cup butter</li></ul>
			<h3>Make the dough</h3><ul><li>Mix the flour and the butter well.</li></ul><h3>Bake</h3><ul><li>Bake the cookies for ten minutes.</li></ul>
			<h2>More cookie recipes</h2><ul><li>Sugar cookies with royal icing</li></ul>`,
			[]string{"4 cups flour", "1 cup butter"}, []string{"", ""},
			[]string{"Mix the flour and the butter well.", "Bake the cookies for ten minutes."}},
	}
	for _, c := range cases {
		page := "<html><head><title>Receta</title></head><body><h1>Receta</h1>" + c.body + "</body></html>"
		got, err := (&RecipeScrapingService{}).scrapeHTML(page, "https://example.com/r")
		require.NoError(t, err, c.name)
		assert.Equal(t, c.lines, rawLines(got.Ingredients), c.name)
		assert.Equal(t, c.sections, sectionsOf(got.Ingredients), c.name)
		assert.Equal(t, c.steps, strings.Split(got.InstructionsMD, "\n\n"), c.name)
	}
}

func TestScrapeHTMLRefusesAPageOfListsThatAreNotIngredients(t *testing.T) {
	pages := map[string]string{
		"en roundup": `<h1>25 easy dinners</h1><h2>Weeknight favourites</h2><ul><li><a href="/a">Lemon chicken traybake</a></li>
			<li><a href="/b">Creamy tomato pasta</a></li><li><a href="/c">Beef and broccoli stir fry</a></li></ul>`,
		"de index": `<h1>Rezepte von A bis Z</h1><ul><li>Apfelkuchen</li><li>Bratkartoffeln</li><li>Käsespätzle</li><li>Zwiebelkuchen</li></ul>`,
	}
	for name, body := range pages {
		_, err := (&RecipeScrapingService{}).scrapeHTML("<html><body>"+body+"</body></html>", "https://example.com/r")
		assert.Error(t, err, name)
	}
}

func TestScrapeHTMLShowsStructuredTextAsAPersonReadsIt(t *testing.T) {
	page := `<html><head><script type="application/ld+json">{"@type": "Recipe",
	  "name": "Peanut butter &amp; jelly oats",
	  "description": "Don&#39;t skip the jam.",
	  "recipeIngredient": ["1.5 cups cooked &amp; drained chickpeas", "200&nbsp;g Erdbeeren"],
	  "recipeInstructions": [
	    {"@type": "HowToStep", "text": "Auf einem Kuchenrost&nbsp; erkalten lassen.&nbsp;<br />Dann <b>servieren</b>."},
	    {"@type": "HowToStep", "text": "Tobias zegt: &quot;Na 3 dagen&quot; &gt; vers."}
	  ]}</script></head><body></body></html>`
	got, err := (&RecipeScrapingService{}).scrapeHTML(page, "https://example.com/r")
	require.NoError(t, err)
	assert.Equal(t, "Peanut butter & jelly oats", got.Title)
	assert.Equal(t, "Don't skip the jam.", got.Description)
	assert.Equal(t, "1.5 cups cooked & drained chickpeas", got.Ingredients[0].RawText)
	assert.Equal(t, "200 g Erdbeeren", got.Ingredients[1].RawText)
	assert.Equal(t, "Auf einem Kuchenrost erkalten lassen. Dann servieren.\n\nTobias zegt: \"Na 3 dagen\" > vers.", got.InstructionsMD)
}

func TestScrapeHTMLStepsLeaveOutNotesAndSignOffs(t *testing.T) {
	for _, tc := range []struct {
		lang  string
		steps []string
		want  []string
	}{
		{"en", []string{"Bake for 35 minutes.", "Storage information : Store leftovers at room temperature.", "Tools: I have this food processor."}, []string{"Bake for 35 minutes."}},
		{"en", []string{"Mix.", "Note: If your caramel is not smooth, blend it again.", "Pour over the cake."}, []string{"Mix.", "Pour over the cake."}},
		{"de", []string{"Die Forellen backen.", "Tipp: Du kannst auch TK-Forellen verwenden."}, []string{"Die Forellen backen."}},
		{"fr", []string{"Poêler les noix.", "Anti-gaspi : Des noix en trop ? On ne les recongèle pas."}, []string{"Poêler les noix."}},
		{"es", []string{"Hornear.", "Si quieres ver la preparación con más detalle, puedes mirar nuestro vídeo."}, []string{"Hornear."}},
		{"nl", []string{"Vul de bakjes.", "Bekijk hier het recept voor zelfgemaakte pasteibakjes."}, []string{"Vul de bakjes."}},
		{"en", []string{"See the note below and whisk the eggs with the sugar until pale.", "Serve and enjoy the cake with friends and family."}, []string{"See the note below and whisk the eggs with the sugar until pale.", "Serve and enjoy the cake with friends and family."}},
	} {
		steps, _ := json.Marshal(tc.steps)
		page := `<html><head><script type="application/ld+json">{"@type": "Recipe", "name": "R",
		  "recipeIngredient": ["1 egg", "2 g salt"], "recipeInstructions": ` + string(steps) + `}</script></head><body></body></html>`
		got, err := (&RecipeScrapingService{}).scrapeHTML(page, "https://example.com/r")
		require.NoError(t, err)
		assert.Equal(t, strings.Join(tc.want, "\n\n"), got.InstructionsMD, tc.lang)
	}
}

func TestScrapeRecipeSendsAVideoSiteLinkToTheVideoReader(t *testing.T) {
	// A channel page is refused by the video reader before any request; the
	// page fetcher would have tried to download it.
	_, err := NewRecipeScrapingService().ScrapeRecipe(context.Background(), "https://www.youtube.com/@somecook")
	require.Error(t, err)
	assert.Contains(t, err.Error(), "is not a video")
}

func TestScrapeHTMLCountsServingsTheWayAPersonReadsTheYield(t *testing.T) {
	for yield, want := range map[string]int{
		"4":                                    4,
		"4 servings":                           4,
		"Serves 6":                             6,
		"9 slices, 4 serving(s)":               4,
		"Makes one 9x5\" loaf (8–10 servings)": 8,
		"ten rolls or one loaf":                10,
		"one 13\" x 18\" pizza":                1,
		"Für 4 Personen":                       4,
		"6 personnes":                          6,
		"4-6 raciones":                         4,
		"Voor 2 personen":                      2,
		"12 Stück":                             12,
		"6 to 8 servings":                      6,
		"3 à 4 personen":                       3,
		"about 2 dozen medium pancakes":        24,
		"1 Dutzend":                            12,
		"2 dozen, 8 servings":                  8,
	} {
		y, _ := json.Marshal(yield)
		page := `<html><head><script type="application/ld+json">{"@type": "Recipe", "name": "R",
		  "recipeIngredient": ["1 egg", "2 g salt"], "recipeInstructions": "Mix.", "recipeYield": ` + string(y) + `}</script></head><body></body></html>`
		got, err := (&RecipeScrapingService{}).scrapeHTML(page, "https://example.com/r")
		require.NoError(t, err)
		require.NotNil(t, got.ServingsCount, yield)
		assert.Equal(t, want, *got.ServingsCount, yield)
		require.NotNil(t, got.Servings)
		assert.Equal(t, yield, *got.Servings, "the yield as written stays")
	}
}

func TestScrapeHTMLTakesYieldAndTimesFromAStructuredRecipeWithoutIngredients(t *testing.T) {
	page := `<html><head><script type="application/ld+json">{"@type": "Recipe", "name": "Croquetas de berenjena",
	  "recipeYield": "8", "prepTime": "PT30M", "cookTime": "PT30M", "image": "https://example.com/c.jpg"}</script></head>
	<body><h1>Croquetas de berenjena</h1>
	<h3>Ingredientes</h3><ul><li>1 berenjena grande</li><li>300 g de leche</li><li>55 g de mantequilla</li></ul>
	<h2>Cómo hacer croquetas</h2><p>Freímos las croquetas en aceite bien caliente.</p></body></html>`
	got, err := (&RecipeScrapingService{}).scrapeHTML(page, "https://example.com/r")
	require.NoError(t, err)
	require.NotNil(t, got.ServingsCount)
	assert.Equal(t, 8, *got.ServingsCount)
	require.NotNil(t, got.PrepTimeMinutes)
	assert.Equal(t, 30, *got.PrepTimeMinutes)
	require.NotNil(t, got.ImageURL)
	assert.Equal(t, "https://example.com/c.jpg", *got.ImageURL)
	assert.Len(t, got.Ingredients, 3)
}

func TestScrapeHTMLKeepsTheStructuredIngredientsOverALongerListOnThePage(t *testing.T) {
	page := `<html><head><script type="application/ld+json">{"@type": "Recipe", "name": "Blanquette de veau",
	  "recipeIngredient": ["70 g de beurre", "2 poireaux"], "recipeInstructions": "Cuire."}</script></head>
	<body><ul>
	<li class="wprm-recipe-ingredient">Nos menus 3€, 2€, 1€ avec</li>
	<li class="wprm-recipe-ingredient">Prix Marmiton 2025</li>
	<li class="wprm-recipe-ingredient">Prix Marmiton 2026</li>
	<li class="wprm-recipe-ingredient">Recettes Noël</li>
	<li class="wprm-recipe-ingredient">Préparation : 45 min</li>
	<li class="wprm-recipe-ingredient">Desserts de Noël</li>
	</ul></body></html>`
	got, err := (&RecipeScrapingService{}).scrapeHTML(page, "https://example.com/r")
	require.NoError(t, err)
	var raw []string
	for _, ing := range got.Ingredients {
		raw = append(raw, ing.RawText)
	}
	assert.Equal(t, []string{"70 g de beurre", "2 poireaux"}, raw)
}

// Whoever pastes a link also decides what is behind it: a page made of
// thousands of lines in thousands of places is given up on, not worked through.
func TestScrapeHTMLGivesUpOnAPageMadeToBeSlow(t *testing.T) {
	var lines []string
	for i := range 3000 {
		lines = append(lines, fmt.Sprintf(`"%d g flour number %d"`, i, i))
	}
	page := `<html><body><script type="application/ld+json">{"@type":"Recipe","name":"X","recipeIngredient":[` +
		strings.Join(lines, ",") + `],"recipeInstructions":"mix"}</script><h1>x</h1>` +
		strings.Repeat("<div><h3>For the sauce</h3><p>5 g flour number 5</p></div>", 30000) + "</body></html>"
	done := make(chan error, 1)
	go func() {
		_, err := (&RecipeScrapingService{}).scrapeHTML(page, "https://example.com/x")
		done <- err
	}()
	select {
	case err := <-done:
		require.NoError(t, err)
	case <-time.After(25 * time.Second):
		t.Fatal("still reading the page")
	}
}
