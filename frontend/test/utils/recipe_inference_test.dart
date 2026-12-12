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

    test('a compound is the dish its end names, not what it starts with', () {
      // Meat first, dish last: chicken soup, beef salad.
      expect(inferRecipeTags(title: 'Kippensoep').meal?.concept,
          RecipeTagConcept.soup);
      expect(inferRecipeTags(title: 'Rindfleischsuppe').meal?.concept,
          RecipeTagConcept.soup);
      expect(inferRecipeTags(title: 'Hähnchensalat').meal?.concept,
          RecipeTagConcept.salad);
      expect(inferRecipeTags(title: 'Kipsalade met appel').meal?.concept,
          RecipeTagConcept.salad);
    });

    test('a dish named in the title outweighs the meat in the ingredients', () {
      // In brackets, the title still names the dish.
      final soup = inferRecipeTags(
        title: 'Grandma\'s Favourite (Tomato Soup)',
        ingredients: const ['500 g chicken thighs', '1 kg tomatoes'],
      );
      expect(soup.meal?.concept, RecipeTagConcept.soup);
      final salad = inferRecipeTags(
        title: 'Una (auténtica) ensalada mixta',
        ingredients: const ['1 lata de atún', '2 tomates', '1 lechuga'],
      );
      expect(salad.meal?.concept, RecipeTagConcept.salad);
    });

    test('a rib of celery is not meat', () {
      final guesses = inferRecipeTags(
        title: 'Weeknight vegetable pot',
        ingredients: const [
          '3 celery ribs, chopped',
          '1 rib of celery, sliced',
          '2 carrots',
        ],
      );
      expect(guesses.meal, isNull);
    });

    test('Dutch unit words in the ingredients do not read as Spanish', () {
      // "el" after a number is an eetlepel, not the Spanish article: the
      // title is read from the end, as Dutch is.
      final guesses = inferRecipeTags(
        title: 'Rösti ovenschotel met prei',
        ingredients: const [
          '2 el olijfolie',
          '1 el bloem',
          '1 tl zout',
          '1 prei'
        ],
      );
      expect(guesses.meal?.concept, RecipeTagConcept.main);
      expect(guesses.meal?.evidence, ['ovenschotel']);
    });

    test('general dish words in five languages', () {
      RecipeTagGuesses tags(String title) => inferRecipeTags(title: title);
      for (final (title, meal, cuisine) in [
        ('Sangría blanca', RecipeTagConcept.drink, RecipeTagConcept.spanish),
        ('Tinto de verano', RecipeTagConcept.drink, RecipeTagConcept.spanish),
        (
          'Croquetas de pollo',
          RecipeTagConcept.snack,
          RecipeTagConcept.spanish
        ),
        (
          'Tortilla de patatas con cebolla',
          RecipeTagConcept.main,
          RecipeTagConcept.spanish
        ),
        (
          'Huevos rotos con chorizo',
          RecipeTagConcept.main,
          RecipeTagConcept.spanish
        ),
        ('Leche frita', RecipeTagConcept.dessert, RecipeTagConcept.spanish),
        ('Crêpes au sucre', RecipeTagConcept.dessert, RecipeTagConcept.french),
        (
          'Tarte Tatin aux poires',
          RecipeTagConcept.dessert,
          RecipeTagConcept.french
        ),
        ('Île flottante', RecipeTagConcept.dessert, RecipeTagConcept.french),
        ('Riz au lait vanillé', RecipeTagConcept.dessert, null),
        ('Pain doré au four', RecipeTagConcept.breakfast, null),
        ('Tostadas francesas', RecipeTagConcept.breakfast, null),
        ('Eton mess', RecipeTagConcept.dessert, null),
        ('Quarkspeise mit Beeren', RecipeTagConcept.dessert, null),
        ('Vlaflip', RecipeTagConcept.dessert, null),
        ('Borscht', RecipeTagConcept.soup, null),
        ('Carottes râpées', RecipeTagConcept.salad, RecipeTagConcept.french),
        ('Omas Kartoffelpuffer', RecipeTagConcept.side, null),
      ]) {
        final guesses = tags(title);
        expect(guesses.meal?.concept, meal, reason: title);
        expect(guesses.cuisine?.concept, cuisine, reason: title);
      }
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
