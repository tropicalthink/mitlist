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
    List<Recipe> saved, List<Dinner> before, DateTime date);

class _Fixture {
  final List<Recipe> recipes;
  final List<Dinner> dinners;
  _Fixture(this.recipes, this.dinners);

  factory _Fixture.load() {
    final json = jsonDecode(
        File('test/fixtures/meal_history/household_12w.json')
            .readAsStringSync()) as Map<String, dynamic>;
    return _Fixture(
      [
        for (final r in json['recipes'] as List)
          Recipe.fromJson((r as Map).cast<String, dynamic>()),
      ],
      [
        for (final d in json['dinners'] as List)
          (
            date: DateTime.parse(d['date'] as String),
            recipeId: d['recipe_id'] as String,
          ),
      ],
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

_Score _replay(_Fixture f, Ordering order) {
  final first = f.dinners.first.date;
  final from = first.add(const Duration(days: 28)); // week 5
  var count = 0, top3 = 0, rankSum = 0;
  for (final dinner in f.dinners.where((d) => !d.date.isBefore(from))) {
    final saved = f.recipes
        .where((r) =>
            !r.createdAt.isAfter(dinner.date.add(const Duration(days: 1))))
        .toList();
    final before =
        f.dinners.where((d) => d.date.isBefore(dinner.date)).toList();
    final ranked = order(saved, before, dinner.date);
    final rank = ranked.indexWhere((r) => r.id == dinner.recipeId) + 1;
    expect(rank, greaterThan(0), reason: '${dinner.recipeId} not offered');
    count++;
    rankSum += rank;
    if (rank <= 3) top3++;
  }
  return _Score(count, top3, rankSum / count);
}

/// The picker today: the device's recipe cache, newest edit first.
List<Recipe> cacheOrder(List<Recipe> saved, List<Dinner> _, DateTime date) {
  DateTime touched(Recipe r) =>
      r.updatedAt.isAfter(date) ? r.createdAt : r.updatedAt;
  return [...saved]..sort((a, b) => touched(b).compareTo(touched(a)));
}

/// The picker's suggestions: the ranker over the same cache order.
List<Recipe> ranked(List<Recipe> saved, List<Dinner> before, DateTime date) => [
      for (final s in rankMealSuggestions(
        recipes: cacheOrder(saved, before, date),
        history: [
          for (final d in before)
            (date: d.date, slot: 'dinner', recipeId: d.recipeId),
        ],
        week: const [],
        date: date,
        slot: 'dinner',
      ))
        s.recipe,
    ];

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
}
