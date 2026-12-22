package services

import (
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Pages in our own words, each laid out like a real page that imported
// wrongly (live links, 2026-12-22).
func TestLoosePages(t *testing.T) {
	const news = `<ul><li><a href="/f1">1 Formel</a></li><li><a href="/hb">2027 Handball-WM</a></li><li><a>2. Bundesliga</a></li></ul>`
	cases := []struct {
		name, html  string
		ingredients []string
		steps       []string
	}{
		{"the whole list in one string", `<script type="application/ld+json">{"@type":"Recipe","name":"Schnecken",
			"recipeIngredient":"Ergibt 12 Stück\n\nFür den Teig\n500 g Mehl&nbsp;\n60 g Butter, weich\nFür den Guss\n100 g Puderzucker",
			"recipeInstructions":"Mehl und Butter verkneten.\nMit Guss bestreichen."}</script>`,
			[]string{"Für den Teig|500 g Mehl", "Für den Teig|60 g Butter, weich", "Für den Guss|100 g Puderzucker"},
			[]string{"Mehl und Butter verkneten.", "Mit Guss bestreichen."}},
		{"the list as a sentence", `<script type="application/ld+json">{"@type":"Recipe","name":"Tortilla",
			"recipeIngredient":"Ingredientes para 4 personas: 4 patatas medianas, 1,5 dl de leche, 1 cebolla (grande, dulce), ¼ l de aceite de oliva y sal.",
			"recipeInstructions":"Freír las patatas."}</script>`,
			[]string{"|4 patatas medianas", "|1,5 dl de leche", "|1 cebolla (grande, dulce)", "|¼ l de aceite de oliva", "|sal"},
			[]string{"Freír las patatas."}},
		{"lines parted by br under bold labels", `<h1>Linsensuppe</h1><p><strong>Zutaten</strong><br>100 g Speck<br>1 EL Paprikapulver<br>1 Zwiebel<br>Majoran</p>
			<p><strong>Zubereitung</strong><br>Speck und Zwiebel anrösten, Linsen dazugeben.</p><p>Mit frischem Brot genießen.</p>
			<p><strong>Tipp</strong><br>Schmeckt auch mit weißen Bohnen aus der Dose.</p>`,
			[]string{"|100 g Speck", "|1 EL Paprikapulver", "|1 Zwiebel", "|Majoran"},
			[]string{"Speck und Zwiebel anrösten, Linsen dazugeben.", "Mit frischem Brot genießen."}},
		{"steps as numbered headings", `<h1>Tortilla</h1><p><strong>Ingredientes 4 personas:</strong></p><ul><li>4 patatas</li><li>8 huevos</li><li>500 ml de aceite</li></ul>
			<h2>1. Fríe las patatas:</h2><p>Corta las patatas y fríelas a fuego lento.</p>
			<h2>2. Une los huevos:</h2><p>Bate los huevos y añade las patatas.</p>
			<p>Seguimos con otra receta para mañana.</p><h3>Lo más leído</h3><p>Una noticia que no tiene nada que ver.</p>`,
			[]string{"|4 patatas", "|8 huevos", "|500 ml de aceite"},
			[]string{"Fríe las patatas: Corta las patatas y fríelas a fuego lento.", "Une los huevos: Bate los huevos y añade las patatas."}},
		{"a news page with headlines around", news + `<h1>Zimtschnecken</h1><h3>Genuss auf Schwedisch</h3><p>Süßes Gebäck gehört auf jede Kaffeetafel im Land.</p>
			<ul><li>75 ml Milch</li><li>250 g Mehl</li><li>ein halber Würfel Hefe</li><li>1 Ei</li></ul>
			<h3>Den Hefeteig zubereiten</h3><p>Die Hefe mit der Milch und dem Mehl verrühren.</p>
			<h3>Die Füllung</h3><p>Den Teig ausrollen und mit Zimt bestreuen.</p><h2>Schlagzeilen</h2><ul><li>3 Gewinnt</li></ul>`,
			[]string{"|75 ml Milch", "|250 g Mehl", "|ein halber Würfel Hefe", "|1 Ei"},
			[]string{"Die Hefe mit der Milch und dem Mehl verrühren.", "Den Teig ausrollen und mit Zimt bestreuen."}},
		{"no heading, lines in one paragraph", `<h1>Pancakes</h1><h2>Pancakes</h2><p>2 cups flour<br>2 tablespoons sugar<br>1 egg</p>
			<p>Mix together flour, sugar and egg; set aside.</p><p>Cook on a hot griddle until browned.</p><p>Yields 16 5-inch hotcakes.</p>`,
			[]string{"|2 cups flour", "|2 tablespoons sugar", "|1 egg"},
			[]string{"Mix together flour, sugar and egg; set aside.", "Cook on a hot griddle until browned."}},
		{"the words inside the headings", `<h1>Schnecken</h1><h2>Die wichtigsten Zutaten für Schnecken</h2><p>Das Wichtigste ist der Teig.</p>
			<h3>Diese Zutaten brauchst du für den Teig</h3><ul><li>400 g Mehl</li><li>50 g Zucker</li><li>1 Ei</li></ul>
			<h3>Das benötigst du für die Füllung</h3><ul><li>70 g Butter</li><li>1 EL Zimt</li></ul>
			<h2>Rezept-Anleitung für Schnecken</h2><p>1. Die Butter schmelzen und mit der Milch verrühren.</p><p>2. Den Teig eine Stunde ruhen lassen.</p>`,
			nil, nil},
		{"a step among the ingredients", `<script type="application/ld+json">{"@type":"Recipe","name":"Suppe",
			"recipeIngredient":["2 EL Öl","200 g Linsen","Lösche die Mischung mit Gemüsebrühe ab und lasse sie köcheln."],
			"recipeInstructions":["Brate die Linsen an.","Lösche die Mischung mit Gemüsebrühe ab und lasse sie köcheln."]}</script>`,
			[]string{"|2 EL Öl", "|200 g Linsen"},
			[]string{"Brate die Linsen an.", "Lösche die Mischung mit Gemüsebrühe ab und lasse sie köcheln."}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got, err := (&RecipeScrapingService{}).scrapeHTML("<html><body>"+tc.html+"</body></html>", "https://example.com/r")
			require.NoError(t, err)
			if tc.ingredients == nil {
				require.Len(t, got.Ingredients, 5)
				assert.Equal(t, "400 g Mehl", got.Ingredients[0].RawText)
				assert.Equal(t, "1 EL Zimt", got.Ingredients[4].RawText)
				assert.Contains(t, got.InstructionsMD, "Die Butter schmelzen")
				assert.Contains(t, got.InstructionsMD, "eine Stunde ruhen")
				return
			}
			var lines []string
			for _, i := range got.Ingredients {
				lines = append(lines, i.Section+"|"+i.RawText)
			}
			assert.Equal(t, tc.ingredients, lines)
			assert.Equal(t, tc.steps, strings.Split(got.InstructionsMD, "\n\n"))
		})
	}
}

// Pages with a few numbers in their lists are not recipes.
func TestPagesThatAreNoRecipe(t *testing.T) {
	for name, page := range map[string]string{
		"a brand's category": `<h1>Stamppot recepten</h1><div class="ingredients"><ul><li>5 leuke traktaties voor op school</li><li>CUP A SOUP</li></ul></div><ol><li>Snijd de geschilde aardappelen in stukken.</li></ol>`,
		"headlines":          `<h1>Nachrichten</h1><ul><li>2 Verletzte bei Unfall</li><li>3 Tipps für den Winter</li><li>10 Fragen an den Kanzler</li></ul><p>Eine lange Meldung über gar nichts.</p>`,
	} {
		clip, err := (&RecipeScrapingService{}).scrapeHTML("<html><body>"+page+"</body></html>", "https://example.com/x")
		assert.Error(t, err, name)
		assert.Nil(t, clip, name)
	}
}
