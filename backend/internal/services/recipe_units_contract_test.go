package services

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"testing"
)

// unitsContractPath is the unit lexicon as the app reads it.
var unitsContractPath = filepath.Join("..", "..", "..", "contracts", "recipes", "units.json")

// TestIngredientUnitsContract keeps contracts/recipes/units.json in step with
// IngredientUnits, so the app converts and merges amounts with the same
// table the server parses them with. RECIPE_UNITS_WRITE=1 rewrites it.
func TestIngredientUnitsContract(t *testing.T) {
	type unit struct {
		Code      string   `json:"code"`
		Kind      UnitKind `json:"kind"`
		Factor    float64  `json:"factor"`
		Container bool     `json:"container,omitempty"`
		Loose     bool     `json:"loose,omitempty"`
		Trails    bool     `json:"trails,omitempty"`
		Forms     []string `json:"forms"`
		Suffixes  []string `json:"suffixes,omitempty"`
	}
	units := make([]unit, len(IngredientUnits))
	for i, u := range IngredientUnits {
		units[i] = unit{u.Code, u.Kind, u.Factor, u.Container, u.Loose, u.Trails, u.Forms, u.Suffixes}
	}
	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	enc.SetEscapeHTML(false)
	enc.SetIndent("", "  ")
	if err := enc.Encode(struct {
		Units []unit `json:"units"`
	}{units}); err != nil {
		t.Fatal(err)
	}

	if os.Getenv("RECIPE_UNITS_WRITE") == "1" {
		if err := os.MkdirAll(filepath.Dir(unitsContractPath), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(unitsContractPath, buf.Bytes(), 0o644); err != nil {
			t.Fatal(err)
		}
		return
	}
	got, err := os.ReadFile(unitsContractPath)
	if err != nil {
		t.Fatalf("read %s: %v", unitsContractPath, err)
	}
	if !bytes.Equal(got, buf.Bytes()) {
		t.Fatalf("%s is stale: run RECIPE_UNITS_WRITE=1 go test ./internal/services -run TestIngredientUnitsContract, then RECIPE_UNITS_WRITE=1 flutter test test/utils/recipe_units_test.dart", unitsContractPath)
	}
}
