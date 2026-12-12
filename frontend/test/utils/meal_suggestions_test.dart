import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/utils/meal_suggestions.dart';

final _monday = DateTime(2026, 12, 14);

Recipe _recipe(String id, {DateTime? saved}) {
  final at = (saved ?? DateTime(2025, 6, 1)).toUtc().toIso8601String();
  return Recipe.fromJson(
      {'id': id, 'title': id, 'created_at': at, 'updated_at': at});
}

PlannedMeal _dinner(String recipeId, int daysBefore) => (
      date: _monday.subtract(Duration(days: daysBefore)),
      slot: 'dinner',
      recipeId: recipeId,
    );

List<String> _ids(List<MealSuggestion> s) => [for (final x in s) x.recipe.id];

void main() {
  test('a recipe the house plans every week, a week since, comes first', () {
    final ranked = rankMealSuggestions(
      recipes: [_recipe('salad'), _recipe('soup'), _recipe('bolognese')],
      history: [
        for (final d in [7, 14, 21, 28]) _dinner('bolognese', d),
        _dinner('soup', 40),
      ],
      week: const [],
      date: _monday,
      slot: 'dinner',
    );
    expect(ranked.first.recipe.id, 'bolognese');
    expect(ranked.first.reason,
        isA<UsuallyEvery>().having((r) => r.weeks, 'weeks', 1));
  });

  test('a fortnightly curry two weeks on outranks one planned last week', () {
    final ranked = rankMealSuggestions(
      recipes: [_recipe('curry'), _recipe('chili')],
      history: [
        for (final d in [14, 28, 42]) _dinner('curry', d),
        for (final d in [7, 21, 35]) _dinner('chili', d),
      ],
      week: const [],
      date: _monday,
      slot: 'dinner',
    );
    expect(_ids(ranked), ['curry', 'chili']);
    expect(ranked.first.reason,
        isA<UsuallyEvery>().having((r) => r.weeks, 'weeks', 2));
  });

  test('planned in the last six days or already this week: last, no reason',
      () {
    final ranked = rankMealSuggestions(
      recipes: [_recipe('bolognese'), _recipe('pizza'), _recipe('stew')],
      history: [
        for (final d in [3, 10, 17, 24]) _dinner('bolognese', d),
        for (final d in [7, 14, 21]) _dinner('pizza', d),
        _dinner('stew', 50),
      ],
      week: [
        (
          date: _monday.add(const Duration(days: 3)),
          slot: 'dinner',
          recipeId: 'pizza'
        ),
      ],
      date: _monday,
      slot: 'dinner',
    );
    expect(_ids(ranked).first, 'stew');
    expect(_ids(ranked).sublist(1), containsAll(['bolognese', 'pizza']));
    expect(
        ranked.where((s) => s.recipe.id != 'stew'),
        everyElement(isA<MealSuggestion>()
            .having((s) => s.recent, 'recent', true)
            .having((s) => s.reason, 'reason', isNull)));
  });

  test('a recipe saved this month and never planned gets a suggested place',
      () {
    final staples = ['a', 'b', 'c', 'd', 'e', 'f'];
    final ranked = rankMealSuggestions(
      recipes: [
        for (final s in staples) _recipe(s),
        _recipe('new', saved: _monday.subtract(const Duration(days: 5))),
        _recipe('old-never'),
      ],
      history: [
        for (final s in staples)
          for (final d in [7, 14, 21]) _dinner(s, d),
      ],
      week: const [],
      date: _monday,
      slot: 'dinner',
    );
    final suggested = ranked.take(suggestionCount).toList();
    final fresh = suggested.where((s) => s.recipe.id == 'new');
    expect(fresh, hasLength(1));
    expect(fresh.single.reason, isA<NewRecipe>());
    expect(ranked.firstWhere((s) => s.recipe.id == 'old-never').reason, isNull);
  });

  test('says how long since a recipe planned once, and names favourites', () {
    final ranked = rankMealSuggestions(
      recipes: [_recipe('once'), _recipe('favourite')],
      history: [
        _dinner('once', 35),
        // Every other week, four times, the last a week ago: not due yet.
        for (final d in [7, 21, 35, 49]) _dinner('favourite', d),
      ],
      week: const [],
      date: _monday,
      slot: 'dinner',
    );
    MealSuggestion of(String id) => ranked.firstWhere((s) => s.recipe.id == id);
    expect(of('once').reason,
        isA<NotHadInWeeks>().having((r) => r.weeks, 'weeks', 5));
    expect(of('favourite').reason,
        isA<Favourite>().having((r) => r.timesPlanned, 'times', 4));
  });

  test('the same history in any order ranks the same', () {
    final recipes = [_recipe('x'), _recipe('y'), _recipe('z')];
    final history = [
      _dinner('x', 7),
      _dinner('y', 14),
      _dinner('x', 14),
      _dinner('z', 30),
      _dinner('y', 28),
    ];
    List<String> rank(List<PlannedMeal> h) => _ids(rankMealSuggestions(
        recipes: recipes,
        history: h,
        week: const [],
        date: _monday,
        slot: 'dinner'));
    expect(rank(history.reversed.toList()), rank(history));
  });

  test('meals planned in another slot do not make a dinner due', () {
    final ranked = rankMealSuggestions(
      recipes: [_recipe('porridge'), _recipe('stew')],
      history: [
        for (final d in [7, 14, 21])
          (
            date: _monday.subtract(Duration(days: d)),
            slot: 'breakfast',
            recipeId: 'porridge',
          ),
        for (final d in [14, 28]) _dinner('stew', d),
      ],
      week: const [],
      date: _monday,
      slot: 'dinner',
    );
    expect(ranked.first.recipe.id, 'stew');
  });
}
