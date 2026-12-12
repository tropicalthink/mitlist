import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/utils/recipe_ingredient_sections.dart';

const _imported = [
  RecipeClipIngredient(
    rawText: '1 onion, finely chopped',
    name: 'onion',
    quantity: 1,
    note: 'finely chopped',
    section: 'For the sauce',
  ),
  RecipeClipIngredient(
    rawText: '400 g tomatoes',
    name: 'tomatoes',
    quantity: 400,
    unit: 'g',
    section: 'For the sauce',
  ),
  RecipeClipIngredient(
    rawText: '200 g spaghetti',
    name: 'spaghetti',
    quantity: 200,
    unit: 'g',
    section: 'For the pasta',
  ),
];

List<CreateIngredientRequest> _save(List<String> lines) => ingredientsFromLines(
      lines,
      kept: [
        for (final ingredient in _imported)
          (ingredient.rawText, CreateIngredientRequest.fromClip(ingredient)),
      ],
    );

void main() {
  test('an edited import keeps the notes and groups of the lines it kept', () {
    final saved = _save([
      '1 onion, finely chopped',
      '500 g tomatoes',
      'basil',
      '200 g spaghetti',
    ]);

    expect(saved.map((i) => i.section), [
      'For the sauce',
      'For the sauce',
      'For the sauce',
      'For the pasta',
    ]);
    expect(saved.first.name, 'onion');
    expect(saved.first.note, 'finely chopped');
    expect(saved[1].rawText, '500 g tomatoes');
    expect(saved[2].rawText, 'basil');
  });

  test('a changed or added line goes as written, for the server to read', () {
    final saved = _save(['1 onion, finely chopped', '2 red onions']);
    expect(saved.last.toJson(), {
      'name': '',
      'quantity': '',
      'unit': '',
      'raw_text': '2 red onions',
      'section': 'For the sauce',
    });
  });

  test('with as many lines as before, a changed line keeps its own group', () {
    final saved = _save([
      '1 onion, finely chopped',
      '400 g tomatoes',
      '250 g spaghetti',
    ]);
    expect(saved.map((i) => i.section),
        ['For the sauce', 'For the sauce', 'For the pasta']);
  });

  test('a line typed above the first imported one joins the first group', () {
    expect(_save(['salt', '200 g spaghetti']).map((i) => i.section),
        ['For the sauce', 'For the pasta']);
  });

  test('groups follow the recipe order, a heading met again starts anew', () {
    RecipeIngredient ing(String name, String section) =>
        RecipeIngredient(id: name, recipeId: 'r', name: name, section: section);
    final groups = groupIngredients([
      ing('salt', ''),
      ing('onion', 'Sauce'),
      ing('tomatoes', 'Sauce'),
      ing('spaghetti', 'Pasta'),
      ing('basil', 'Sauce'),
    ]);
    expect(groups.map((g) => g.heading), ['', 'Sauce', 'Pasta', 'Sauce']);
    expect(groups[1].items.map((i) => i.name), ['onion', 'tomatoes']);
  });
}
