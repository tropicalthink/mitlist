package services

import (
	"testing"

	"github.com/stretchr/testify/assert"
)

// What a person sees on an imported line: amount (and the range's high end),
// the unit's code, the name that goes on a shopping list, and the note.
func TestParseIngredient(t *testing.T) {
	cases := []struct {
		raw    string
		qty    float64
		qtyMax float64
		unit   string
		name   string
		note   string
	}{
		// English
		{"2 cups flour", 2, 0, "cup", "flour", ""},
		{"2 red onions", 2, 0, "", "red onions", ""},
		{"1 cup all-purpose flour, sifted", 1, 0, "cup", "all-purpose flour", "sifted"},
		{"1 1/2 tsp salt", 1.5, 0, "tsp", "salt", ""},
		{"1½ cups (300 g) sugar", 1.5, 0, "cup", "sugar", "300 g"},
		{"3 cloves garlic, minced", 3, 0, "clove", "garlic", "minced"},
		{"1-2 Tbsp tamari", 1, 2, "tbsp", "tamari", ""},
		{"8 to 10 pounds short ribs", 8, 10, "lb", "short ribs", ""},
		{"a pinch of salt", 1, 0, "pinch", "salt", ""},
		{"a 2-inch knob of fresh ginger (peeled)", 1, 0, "knob", "fresh ginger", "2-inch, peeled"},
		{"½ a lemon", 0.5, 0, "", "lemon", ""},
		{"3 x 135g cans tuna chunks in brine, drained", 3, 0, "can", "tuna chunks in brine", "135g, drained"},
		{"400g can chickpeas, rinsed", 1, 0, "can", "chickpeas", "400g, rinsed"},
		{"1 (14 oz) can diced tomatoes, drained", 1, 0, "can", "diced tomatoes", "14 oz, drained"},
		{"150g/5½oz dark soft brown sugar", 150, 0, "g", "dark soft brown sugar", "5½oz"},
		{"2 large free-range eggs, separated", 2, 0, "", "free-range eggs", "large, separated"},
		{"1 lemon juiced", 1, 0, "", "lemon", "juiced"},
		{"vegetable oil for frying", 0, 0, "", "vegetable oil", "for frying"},
		{"salt, to taste", 0, 0, "", "salt", "to taste"},
		{"2 teaspoons freshly ground black pepper", 2, 0, "tsp", "black pepper", "freshly ground"},
		{"1 cup unsalted butter (optional)", 1, 0, "cup", "unsalted butter", "optional"},
		{"½ teaspoon dried oregano", 0.5, 0, "tsp", "dried oregano", ""},
		{"2 boneless, skinless chicken breasts", 2, 0, "", "boneless, skinless chicken breasts", ""},
		{"4 tsp. Shaoxing wine, dry sherry, or mirin, divided", 4, 0, "tsp", "Shaoxing wine, dry sherry, or mirin", "divided"},
		{"1   cup\n  milk", 1, 0, "cup", "milk", ""},
		{"6 garlic cloves, thinly sliced", 6, 0, "clove", "garlic", "thinly sliced"},
		{"Fresh rosemary sprigs, to serve", 0, 0, "sprig", "Fresh rosemary", "to serve"},
		{"1 pound (about 1 large) Russet or Idaho (baking) potato, peeled", 1, 0, "lb", "Russet or Idaho potato", "about 1 large, baking, peeled"},
		// German
		{"200 g Mehl", 200, 0, "g", "Mehl", ""},
		{"2 EL Olivenöl", 2, 0, "tbsp", "Olivenöl", ""},
		{"2,5 EL Öl", 2.5, 0, "tbsp", "Öl", ""},
		{"2 bis 3 Zwiebeln", 2, 3, "", "Zwiebeln", ""},
		{"2 große Zwiebeln, fein gewürfelt", 2, 0, "", "Zwiebeln", "große, fein gewürfelt"},
		{"1 Prise Salz", 1, 0, "pinch", "Salz", ""},
		{"½Würfel Hefe", 0.5, 0, "cube", "Hefe", ""},
		{"1 Handvoll Basilikum - zum Garnieren", 1, 0, "handful", "Basilikum", "zum Garnieren"},
		{"Salz und Pfeffer", 0, 0, "", "Salz und Pfeffer", ""},
		{"Öl zum Braten", 0, 0, "", "Öl", "zum Braten"},
		{"3 Knoblauchzehen", 3, 0, "clove", "Knoblauch", ""},
		{"175 g Philadelphia®", 175, 0, "g", "Philadelphia®", ""},
		{"150 g Sauerkirsch- Konfitüre", 150, 0, "g", "Sauerkirsch-Konfitüre", ""},
		{"300 g Weizenmehl (Type 405)", 300, 0, "g", "Weizenmehl Type 405", ""},
		{"4 whole cloves", 4, 0, "", "whole cloves", ""},
		{"1 whole head garlic", 1, 0, "head", "garlic", "whole"},
		// French
		{"2 cuillères à soupe d'huile", 2, 0, "tbsp", "huile", ""},
		{"1 gousse d'ail", 1, 0, "clove", "ail", ""},
		{"2 c. à café de sucre", 2, 0, "tsp", "sucre", ""},
		{"Moutarde 2 c. à café", 2, 0, "tsp", "Moutarde", ""},
		{"Lardons 125 g", 125, 0, "g", "Lardons", ""},
		{"5 à 6 pommes", 5, 6, "", "pommes", ""},
		{"une petite pincée de sel", 1, 0, "pinch", "sel", "petite"},
		{"200 g de petits pois", 200, 0, "g", "petits pois", ""},
		{"20 g de beurre fondu", 20, 0, "g", "beurre", "fondu"},
		{"1 filet d'huile d'olive", 1, 0, "splash", "huile d'olive", ""},
		{"2 filets de cabillaud", 2, 0, "fillet", "cabillaud", ""},
		// Spanish
		{"2 cucharadas de aceite", 2, 0, "tbsp", "aceite", ""},
		{"1 taza de harina", 1, 0, "cup", "harina", ""},
		{"3 dientes de ajo", 3, 0, "clove", "ajo", ""},
		{"1 a 2 cucharaditas de comino", 1, 2, "tsp", "comino", ""},
		{"1 cebolla grande", 1, 0, "", "cebolla", "grande"},
		{"Media cucharadita de vainilla", 0.5, 0, "tsp", "vainilla", ""},
		{"sal al gusto", 0, 0, "", "sal", "al gusto"},
		{"400 gramos de garbanzos secos", 400, 0, "g", "garbanzos secos", ""},
		{"Aceite de oliva c/n", 0, 0, "", "Aceite de oliva", "c/n"},
		{"1 huevo M", 1, 0, "", "huevo", "M"},
		// Dutch
		{"1 teen knoflook", 1, 0, "clove", "knoflook", ""},
		{"2 eetlepels peterselie", 2, 0, "tbsp", "peterselie", ""},
		{"1 tot 2 theelepels zout", 1, 2, "tsp", "zout", ""},
		{"Snufje zout", 0, 0, "pinch", "zout", ""},
		{"Klontje boter", 0, 0, "knob", "boter", ""},
		{"Nuez moscada", 0, 0, "", "Nuez moscada", ""},
		{"peper naar smaak", 0, 0, "", "peper", "naar smaak"},
		{"een snufje nootmuskaat", 1, 0, "pinch", "nootmuskaat", ""},
		// No amount, no unit
		{"Salz", 0, 0, "", "Salz", ""},
		{"", 0, 0, "", "", ""},
	}
	for _, tc := range cases {
		t.Run(tc.raw, func(t *testing.T) {
			got := ParseIngredient(tc.raw)
			assert.InDelta(t, tc.qty, got.Quantity, 0.001, "Quantity")
			assert.InDelta(t, tc.qtyMax, got.QuantityMax, 0.001, "QuantityMax")
			assert.Equal(t, tc.unit, got.UnitCode, "UnitCode")
			assert.Equal(t, tc.name, got.Name, "Name")
			assert.Equal(t, tc.note, got.Note, "Note")
		})
	}
}

// The page's own writing of the unit stays; the code is the same in every language.
func TestParseIngredientKeepsUnitAsWritten(t *testing.T) {
	got := ParseIngredient("2 EL Olivenöl")
	assert.Equal(t, "EL", got.Unit)
	assert.Equal(t, "tbsp", got.UnitCode)
	assert.Equal(t, "2 EL Olivenöl", got.RawText)
}

func TestParseIngredientNeverPanics(t *testing.T) {
	for _, raw := range []string{"", " ", "½", "¼ tsp", "a", "some flour", "1-2 cloves garlic", "3 to 4 cups milk", "(", "1 (", "x", "1 x", "2 cloves", "Salz 3", "- , ;", "1/0 cup"} {
		assert.NotPanics(t, func() { ParseIngredient(raw) }, raw)
	}
}

// Short unit words cooks write in each language read as their unit.
func TestParseIngredientReadsShortUnitWords(t *testing.T) {
	cases := []struct {
		raw  string
		qty  float64
		unit string
		name string
	}{
		{"1 k de patatas", 1, "kg", "patatas"},
		{"2 lts de leche", 2, "l", "leche"},
		{"1 doz eggs", 1, "dozen", "eggs"},
		{"2 Tbls butter", 2, "tbsp", "butter"},
		{"1 Pr. Salz", 1, "pinch", "Salz"},
		{"1 Bd. Petersilie", 1, "bunch", "Petersilie"},
		{"2 Suppenlöffel Öl", 2, "tbsp", "Öl"},
		{"2 eetl. olie", 2, "tbsp", "olie"},
		{"1 theel. zout", 1, "tsp", "zout"},
		{"1 koffielepel suiker", 1, "tsp", "suiker"},
		{"2 soeplepels bloem", 2, "tbsp", "bloem"},
		{"1 bte de pois chiches", 1, "can", "pois chiches"},
	}
	for _, c := range cases {
		got := ParseIngredient(c.raw)
		assert.Equal(t, c.qty, got.Quantity, c.raw)
		assert.Equal(t, c.unit, got.UnitCode, c.raw)
		assert.Equal(t, c.name, got.Name, c.raw)
	}
}
