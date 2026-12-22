package services

import (
	"testing"

	"github.com/stretchr/testify/assert"
)

func TestCaptionNutrition(t *testing.T) {
	for text, want := range map[string]map[string]string{
		"Per serving: 520 kcal, 53g protein, 40g carbs, 12.5g fat":                        {"calories": "520 kcal", "proteinContent": "53 g", "carbohydrateContent": "40 g", "fatContent": "12.5 g"},
		"Per serving\ncalories without rice - 375\nprotein - 53g":                         {"calories": "375 kcal", "proteinContent": "53 g"},
		"Nährwerte pro Portion: 612 kcal | 45 g Eiweiß | 60,5 g Kohlenhydrate | 20g Fett": {"calories": "612 kcal", "proteinContent": "45 g", "carbohydrateContent": "60.5 g", "fatContent": "20 g"},
		"430 calories, 30 g de protéines et 9 g de lipides":                               {"calories": "430 kcal", "proteinContent": "30 g", "fatContent": "9 g"},
		"1,050 kcal per bowl": {"calories": "1050 kcal"},
		"Ingredients: 30 g protein powder, 200 g low fat yoghurt": nil,
		"The whole tray is 3200 calories in total":                nil,
		"Bake for 20 minutes at 180":                              nil,
	} {
		assert.Equal(t, want, captionNutrition(text), text)
	}
}
