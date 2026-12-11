import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/recipe_inference.dart';

void main() {
  group('inferRecipeTags', () {
    test('names the dish from the head of the title, with its words', () {
      final guesses = inferRecipeTags(title: 'Easy chicken curry');
      expect(guesses.meal?.concept, RecipeTagConcept.main);
      expect(guesses.meal?.evidence, ['curry']);
    });

    test('reads a German or Dutch compound by its end', () {
      expect(inferRecipeTags(title: 'Omas Grießsuppe').meal?.concept,
          RecipeTagConcept.soup);
      expect(inferRecipeTags(title: 'Rucola-spinaziesoep').meal?.concept,
          RecipeTagConcept.soup);
    });

    test('French and Spanish name the dish first', () {
      final guesses = inferRecipeTags(
        title: 'Tiramisu spéculoos rapide',
        steps: const ['Mélanger le mascarpone et les jaunes avec le sucre.'],
      );
      expect(guesses.meal?.concept, RecipeTagConcept.dessert);
      expect(guesses.cuisine?.concept, RecipeTagConcept.italian);
      expect(guesses.cuisine?.evidence, ['Tiramisu']);
    });

    test('English names it last', () {
      final guesses = inferRecipeTags(title: 'Tiramisu crinkle cookies');
      expect(guesses.meal?.concept, RecipeTagConcept.baking);
      expect(guesses.cuisine, isNull,
          reason: 'cookies that taste of tiramisu are not Italian');
    });

    test('a sauce gets no meal type and no time', () {
      final guesses =
          inferRecipeTags(title: 'Easy caramel sauce', totalMinutes: 10);
      expect(guesses.all, isEmpty);
    });

    test('nothing clear, nothing guessed', () {
      final guesses = inferRecipeTags(
        title: "Grandma's favourite",
        ingredients: const ['potatoes', 'onion', 'salt'],
      );
      expect(guesses.all, isEmpty);
    });

    test('a country in the title names the cuisine; French toast does not', () {
      expect(inferRecipeTags(title: 'Mexican shredded beef').cuisine?.concept,
          RecipeTagConcept.mexican);
      final toast = inferRecipeTags(title: 'Crème brûlée French toast');
      expect(toast.meal?.concept, RecipeTagConcept.breakfast);
      expect(toast.cuisine, isNull);
    });

    test('meat in the ingredients makes a main when the title says nothing',
        () {
      final guesses = inferRecipeTags(
        title: 'Sunday special',
        ingredients: const ['chicken stock', 'chicken thighs', 'onion'],
      );
      expect(guesses.meal?.concept, RecipeTagConcept.main);
      expect(guesses.meal?.evidence, ['chicken thighs']);
    });

    test('quick is 30 minutes or less in all', () {
      expect(inferRecipeTags(title: 'Pasta', totalMinutes: 30).time?.concept,
          RecipeTagConcept.quick);
      expect(inferRecipeTags(title: 'Pasta', totalMinutes: 31).time, isNull);
      expect(
        inferRecipeTags(
          title: 'Pasta',
          prepMinutes: 10,
          cookMinutes: 10,
          steps: const ['Leave the dough to rest overnight.'],
        ).time,
        isNull,
        reason: 'prep and cook leave out the night it rests',
      );
    });
  });

  group('recipeTagText', () {
    test("uses the household's own spelling when it names the same tag", () {
      expect(
        recipeTagText(RecipeTagConcept.dessert,
            languageCode: 'en', householdTags: const ['Weeknight', 'Desserts']),
        'Desserts',
      );
      expect(
        recipeTagText(RecipeTagConcept.dessert,
            languageCode: 'en', householdTags: const ['Nachtisch']),
        'Nachtisch',
      );
    });

    test("else names it in the reader's language", () {
      expect(recipeTagText(RecipeTagConcept.soup, languageCode: 'de'), 'Suppe');
      expect(
          recipeTagText(RecipeTagConcept.quick, languageCode: 'es'), 'Rápida');
      expect(recipeTagText(RecipeTagConcept.main, languageCode: 'pt'), 'Main');
    });
  });
}
