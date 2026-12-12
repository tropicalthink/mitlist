package notifcopy

// RecipeListNote is the note on a list item added from a recipe, in the
// adder's language ("de", "de-AT"), as the app writes it. A language the app
// does not have gets English.
func RecipeListNote(language, title string) string {
	m, known := catalog[baseLanguage(language)]
	if !known {
		m = catalog["en"]
	}
	note, _ := format(m.recipeListItemNote, map[string]string{"title": title})
	return note
}
