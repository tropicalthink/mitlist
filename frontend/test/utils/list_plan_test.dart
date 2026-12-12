// The list a plan makes (plans/064): what goes on, what is already there,
// what the household probably has, and which recipes could not be read.

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/grocery_merge.dart';

final _now = DateTime(2026, 12, 11, 18);

PlannedMeal _meal(List<MealIngredient>? ingredients,
        {int day = 0, double scale = 1, String title = 'Dinner'}) =>
    PlannedMeal(
      date: DateTime(2026, 12, 11 + day),
      title: title,
      scale: scale,
      ingredients: ingredients,
    );

MealIngredient _ing(String name,
        [double quantity = 0, String unit = '', String? id]) =>
    MealIngredient(
        name: name, quantity: quantity, unit: unit, canonicalItemId: id);

ListPlan _plan(
  List<PlannedMeal> meals, {
  List<GroceryLine> open = const [],
  List<({String canonicalItemId, DateTime at})> purchases = const [],
}) =>
    planList(meals: meals, open: open, now: _now, purchases: purchases);

List<(String, double?, String)> _lines(Iterable<ListLine> lines) =>
    [for (final l in lines) (l.name, l.amount, l.unit)];

void main() {
  test('a thing with no amount in two recipes is one bare line', () {
    final plan = _plan([
      _meal([_ing('garlic')], scale: 2),
      _meal([_ing('Garlic')], day: 1),
    ]);
    expect(_lines(plan.toAdd), [('garlic', null, '')]);
  });

  test('an amount found later replaces a bare line instead of a second one',
      () {
    final plan = _plan([
      _meal([_ing('garlic')]),
      _meal([_ing('garlic', 3, 'cloves')], day: 1),
    ]);
    expect(_lines(plan.toAdd), [('garlic', 3.0, 'cloves')]);
  });

  test('counts round up to whole things, measures keep two decimals', () {
    final plan = _plan([
      _meal([
        _ing('eggs', 3),
        _ing('chopped tomatoes', 1, 'can'),
        _ing('flour', 333, 'g'),
      ], scale: 0.5),
    ]);
    expect(_lines(plan.toAdd), [
      ('eggs', 2.0, ''),
      ('chopped tomatoes', 1.0, 'can'),
      ('flour', 166.5, 'g'),
    ]);
  });

  test('cups and grams of one thing are one line with the rest in its note',
      () {
    final plan = _plan([
      _meal([_ing('rice', 1.5, 'cups', 'rice')]),
      _meal([_ing('rice', 200, 'g', 'rice')], day: 1),
    ]);
    final rice = plan.toAdd.single;
    expect((rice.amount, rice.unit), (1.5, 'cups'));
    expect(rice.alsoNeeded, [(200.0, 'g')]);
  });

  test('tops up an open line when the units add up, else leaves it there', () {
    final plan = _plan(
      [
        _meal([
          _ing('onions', 3, '', 'onion'),
          _ing('milk', 200, 'ml'),
          _ing('Salt'),
          _ing('cheese', 2, 'slices'),
        ]),
      ],
      open: const [
        GroceryLine(name: 'Onions', canonicalItemId: 'onion'),
        GroceryLine(name: 'Milk', unit: 'l'),
        GroceryLine(name: 'salt'),
        GroceryLine(name: 'Cheese', unit: 'g'),
      ],
    );
    expect(
      [for (final l in plan.toAdd) (l.name, l.amount, l.unit, l.into)],
      [('Onions', 3.0, '', 0), ('Milk', 0.2, 'l', 1)],
    );
    expect(plan.alreadyOnList, ['salt', 'Cheese']);
  });

  test('days before today are not shopped for', () {
    final plan = _plan([
      _meal([_ing('tortillas', 8)], day: -1),
      _meal([_ing('rice', 200, 'g')]),
    ]);
    expect(_lines(plan.toAdd), [('rice', 200.0, 'g')]);
  });

  test('recipes whose ingredients could not be read are named once', () {
    final plan = _plan([
      _meal(null, title: 'Curry'),
      _meal(null, title: 'Curry', day: 2),
      _meal([_ing('rice', 200, 'g')], day: 1),
    ]);
    expect(plan.skippedRecipes, ['Curry']);
    expect(plan.toAdd, hasLength(1));
  });

  test('something bought in the last three days is probably at home', () {
    final yesterday = DateTime(2026, 12, 10, 9);
    final plan = _plan(
      [
        _meal([
          _ing('olive oil', 2, 'tbsp', 'olive-oil'),
          _ing('butter', 50, 'g', 'butter'),
        ]),
      ],
      purchases: [
        (canonicalItemId: 'olive-oil', at: yesterday),
        (canonicalItemId: 'butter', at: DateTime(2026, 12, 7)),
      ],
    );
    expect(_lines(plan.toAdd), [('butter', 50.0, 'g')]);
    final oil = plan.probablyHave.single;
    expect(oil.line.amount, 2);
    expect((oil.reason as BoughtRecently).on, yesterday);
  });

  test('salt, pepper and oil with no amount are probably in the cupboard', () {
    final plan = _plan([
      _meal([
        _ing('salt and freshly ground black pepper'),
        _ing('Olivenöl'),
        _ing('sel', 1, 'pinch'),
        _ing('salt', 1, 'tsp'),
        _ing('bell pepper'),
      ]),
    ]);
    expect([for (final p in plan.probablyHave) p.line.name],
        ['salt and freshly ground black pepper', 'Olivenöl', 'sel']);
    expect(plan.probablyHave.map((p) => p.reason),
        everyElement(isA<PantryStaple>()));
    // Measured salt is bought on purpose; a bell pepper is a vegetable.
    expect(
        _lines(plan.toAdd), [('salt', 1.0, 'tsp'), ('bell pepper', null, '')]);
  });

  test('water never goes on a list', () {
    final plan = _plan([
      _meal([_ing('water', 500, 'ml'), _ing('cold water'), _ing('Wasser')]),
    ]);
    expect(plan.isEmpty, isTrue);
  });
}
