package services

import (
	"encoding/json"
	"strings"
	"testing"

	"github.com/mitlist-app/mitlist/internal/models"
)

func TestSavedIngredientsCarryTheRangeTheirLineWrites(t *testing.T) {
	ings := []models.RecipeIngredient{
		{Name: "white vinegar", Quantity: "2", Unit: "Tbsp", RawText: "2-3 Tbsp white vinegar"},
		{Name: "Sichuan peppercorns", Quantity: "0.5", Unit: "tablespoons", RawText: "1/2-1 1/2 tablespoons Sichuan peppercorns"},
		{Name: "pommes moyennes", Quantity: "8", RawText: "8 à 9 pommes moyennes"},
		{Name: "flour", Quantity: "250", Unit: "g", RawText: "250 g flour"},
		// The amount was changed after the line was written: one amount.
		{Name: "patatas", Quantity: "5", RawText: "2 o 3 patatas"},
		{Name: "salt"},
	}
	got := withRanges(ings)
	want := []string{"3", "1.5", "9", "", "", ""}
	for i, ing := range got {
		if ing.QuantityMax != want[i] {
			t.Errorf("%q: quantity_max %q, want %q", ing.RawText, ing.QuantityMax, want[i])
		}
	}

	body, err := json.Marshal(got[:4])
	if err != nil {
		t.Fatal(err)
	}
	if n := strings.Count(string(body), `"quantity_max"`); n != 3 {
		t.Errorf("quantity_max sent %d times, want only on the 3 ranges: %s", n, body)
	}
}
