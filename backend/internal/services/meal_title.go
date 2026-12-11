package services

import "github.com/mitlist-app/mitlist/internal/models"

// mealEntryWords name the meals that are not a recipe in the app's languages
// (validation.SupportedLanguages), for what the server writes itself: the
// widgets' tonight and the calendar event titles (the app draws its own).
var mealEntryWords = map[string]struct{ leftovers, out string }{
	"en": {"Leftovers", "Eating out"},
	"de": {"Reste", "Auswärts essen"},
	"es": {"Sobras", "Comer fuera"},
	"fr": {"Restes", "Repas à l'extérieur"},
	"nl": {"Restjes", "Uit eten"},
}

// mealTitle is what a planned meal is called: a recipe meal by its recipe's
// title (empty when the reader may not open it), leftovers as "Leftovers" or
// "Leftovers: Chili" when the recipe they reuse is readable, eating out as
// "Eating out". language is the reader's UI language; nil or unknown reads
// English.
func mealTitle(mp *models.MealPlan, recipeTitle string, language *string) string {
	words := mealEntryWords["en"]
	if language != nil {
		if w, found := mealEntryWords[*language]; found {
			words = w
		}
	}
	switch mp.Kind {
	case models.MealKindLeftovers:
		if recipeTitle != "" {
			return words.leftovers + ": " + recipeTitle
		}
		return words.leftovers
	case models.MealKindOut:
		return words.out
	default:
		return recipeTitle
	}
}
