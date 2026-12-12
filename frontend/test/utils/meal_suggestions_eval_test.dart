import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/utils/meal_suggestions.dart';

// plans/064: replays weeks 5-12 of a synthetic household's dinners. For each
// dinner, an ordering sees only the recipes saved by that day and the
// dinners before it; the score is where the recipe the household actually
// chose lands. Run: flutter test test/utils/meal_suggestions_eval_test.dart

typedef Dinner = ({DateTime date, String recipeId});

/// The recipes in the order shown to the person planning [date].
typedef Ordering = List<Recipe> Function(
  List<Recipe> saved,
  List<Dinner> before,
  DateTime date,
);

List<Recipe> _recipes(Map<String, dynamic> json) => [
      for (final r in json['recipes'] as List)
        Recipe.fromJson((r as Map).cast<String, dynamic>()),
    ];

List<Dinner> _dinners(List<dynamic> json) => [
      for (final d in json)
        (
          date: DateTime.parse(d['date'] as String),
          recipeId: d['recipe_id'] as String,
        ),
    ];

Map<String, dynamic> _read(String name) =>
    jsonDecode(File('test/fixtures/meal_history/$name').readAsStringSync())
        as Map<String, dynamic>;

class _Fixture {
  final List<Recipe> recipes;
  final List<Dinner> dinners;
  _Fixture(this.recipes, this.dinners);

  factory _Fixture.load() {
    final json = _read('household_12w.json');
    return _Fixture(_recipes(json), _dinners(json['dinners'] as List));
  }
}

/// The cooks variant: what the household planned and what it cooked.
class _CooksFixture {
  final List<Recipe> recipes;
  final List<Dinner> plans;
  final List<Dinner> cooks;
  _CooksFixture(this.recipes, this.plans, this.cooks);

  factory _CooksFixture.load() {
    final json = _read('household_12w_cooks.json');
    return _CooksFixture(
      _recipes(json),
      _dinners(json['plans'] as List),
      _dinners(json['cooks'] as List),
    );
  }
}

class _Score {
  final int dinners;
  final int top3;
  final double meanRank;
  const _Score(this.dinners, this.top3, this.meanRank);

  @override
  String toString() =>
      'top-3 $top3/$dinners (${(100 * top3 / dinners).toStringAsFixed(0)}%), '
      'mean rank ${meanRank.toStringAsFixed(2)}';
}

/// Scores [order] on every one of [targets] from week 5: where the recipe
/// eaten that day lands among the recipes saved by then.
_Score _replayOn(
  List<Recipe> recipes,
  List<Dinner> targets,
  List<Recipe> Function(List<Recipe> saved, DateTime date) order,
) {
  final first = targets.first.date;
  final from = first.add(const Duration(days: 28)); // week 5
  var count = 0, top3 = 0, rankSum = 0;
  for (final dinner in targets.where((d) => !d.date.isBefore(from))) {
    final saved = recipes
        .where(
          (r) => !r.createdAt.isAfter(dinner.date.add(const Duration(days: 1))),
        )
        .toList();
    final ranked = order(saved, dinner.date);
    final rank = ranked.indexWhere((r) => r.id == dinner.recipeId) + 1;
    expect(rank, greaterThan(0), reason: '${dinner.recipeId} not offered');
    count++;
    rankSum += rank;
    if (rank <= 3) top3++;
  }
  return _Score(count, top3, rankSum / count);
}

_Score _replay(_Fixture f, Ordering order) => _replayOn(
      f.recipes,
      f.dinners,
      (saved, date) => order(
        saved,
        f.dinners.where((d) => d.date.isBefore(date)).toList(),
        date,
      ),
    );

/// The picker today: the device's recipe cache, newest edit first.
List<Recipe> cacheOrder(List<Recipe> saved, List<Dinner> _, DateTime date) {
  DateTime touched(Recipe r) =>
      r.updatedAt.isAfter(date) ? r.createdAt : r.updatedAt;
  return [...saved]..sort((a, b) => touched(b).compareTo(touched(a)));
}

List<PlannedMeal> _asMeals(Iterable<Dinner> dinners) => [
      for (final d in dinners)
        (date: d.date, slot: 'dinner', recipeId: d.recipeId),
    ];

/// The ranker over the cache order, given what it knows of the household.
List<Recipe> _rank(
  List<Recipe> saved,
  DateTime date, {
  required Iterable<Dinner> plans,
  Iterable<Dinner> cooks = const [],
}) =>
    [
      for (final s in rankMealSuggestions(
        recipes: cacheOrder(saved, const [], date),
        history: _asMeals(plans.where((d) => d.date.isBefore(date))),
        cooks: _asMeals(cooks.where((d) => d.date.isBefore(date))),
        week: const [],
        date: date,
        slot: 'dinner',
      ))
        s.recipe,
    ];

/// The picker's suggestions: the ranker over the same cache order.
List<Recipe> ranked(List<Recipe> saved, List<Dinner> before, DateTime date) =>
    _rank(saved, date, plans: before);

void main() {
  final fixture = _Fixture.load();

  test('cache order (the picker before suggestions)', () {
    final score = _replay(fixture, cacheOrder);
    // ignore: avoid_print
    print('meal eval baseline (cache order): $score');
    expect(score.dinners, greaterThan(40));
  });

  test('the ranker (suggestions by household history)', () {
    final baseline = _replay(fixture, cacheOrder);
    final score = _replay(fixture, ranked);
    // ignore: avoid_print
    print('meal eval ranker: $score');
    expect(score.top3, greaterThan(baseline.top3));
    expect(score.meanRank, lessThan(baseline.meanRank));
  });

  group('cooks variant: plans that differ from what was cooked', () {
    final f = _CooksFixture.load();

    test('the ranker reads cooks first, plans only before the first cook', () {
      final cache = _replayOn(
        f.recipes,
        f.cooks,
        (saved, date) => cacheOrder(saved, const [], date),
      );
      final byPlans = _replayOn(
        f.recipes,
        f.cooks,
        (saved, date) => _rank(saved, date, plans: f.plans),
      );
      final byCooks = _replayOn(
        f.recipes,
        f.cooks,
        (saved, date) => _rank(saved, date, plans: f.plans, cooks: f.cooks),
      );
      // ignore: avoid_print
      print(
        'meal eval cooks variant: cache order $cache; '
        'ranker on plans $byPlans; ranker on cooks $byCooks',
      );
      expect(byCooks.dinners, greaterThan(40));
      expect(byCooks.top3, greaterThan(byPlans.top3));
      expect(byCooks.meanRank, lessThan(byPlans.meanRank));
    });
  });
}
