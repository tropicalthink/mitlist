// What each line a plan makes is for (plans/072 threads): the earliest
// meal that needs it, so "everything for tonight is in" reads true lines.

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/grocery_merge.dart';

final _now = DateTime(2026, 12, 11, 18);

PlannedMeal _meal(String id, List<MealIngredient> ingredients, {int day = 0}) =>
    PlannedMeal(
      id: id,
      date: DateTime(2026, 12, 11 + day),
      title: id,
      ingredients: ingredients,
    );

MealIngredient _ing(String name, [double quantity = 0, String unit = '']) =>
    MealIngredient(name: name, quantity: quantity, unit: unit);

Map<String, String?> _forOf(ListPlan plan) =>
    {for (final l in plan.toAdd) l.name: l.forMealPlanId};

void main() {
  test('each new line is for the meal that needs it', () {
    final plan = planList(meals: [
      _meal('tacos', [_ing('tortillas', 8)]),
      _meal('curry', [_ing('coconut milk', 400, 'ml')], day: 1),
    ], open: const [], now: _now);
    expect(_forOf(plan), {'tortillas': 'tacos', 'coconut milk': 'curry'});
  });

  test('a line two meals share is for the earlier one, in any order', () {
    final plan = planList(meals: [
      _meal('friday', [_ing('onions', 2)], day: 2),
      _meal('wednesday', [_ing('Onions', 1)]),
    ], open: const [], now: _now);
    expect(plan.toAdd.single.amount, 3);
    expect(plan.toAdd.single.forMealPlanId, 'wednesday');
  });

  test('a meal without an id adds lines for nothing', () {
    final plan = planList(meals: [
      PlannedMeal(
          date: DateTime(2026, 12, 11),
          title: 'Soup',
          ingredients: [_ing('leeks', 2)]),
    ], open: const [], now: _now);
    expect(plan.toAdd.single.forMealPlanId, isNull);
  });

  test('a top-up is for the meal; a line that already covers it is named', () {
    final plan = planList(
      meals: [
        _meal('tacos', [_ing('limes', 4), _ing('cilantro')]),
        _meal('pho', [_ing('cilantro')], day: 1),
      ],
      open: const [
        GroceryLine(name: 'limes', unit: ''),
        GroceryLine(name: 'cilantro'),
      ],
      now: _now,
    );
    expect(plan.toAdd.single.name, 'limes');
    expect(plan.toAdd.single.into, 0);
    expect(plan.toAdd.single.forMealPlanId, 'tacos');
    expect(plan.covering, {1: 'tacos'});
  });

  test('a line probably at home still says which meal it is for', () {
    final plan = planList(meals: [
      _meal('pasta', [_ing('salt')]),
    ], open: const [], now: _now);
    expect(plan.probablyHave.single.line.forMealPlanId, 'pasta');
  });
}
