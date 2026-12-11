import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/recipe_inference.dart';

// Scores inferRecipeTags against hand labels for the 062 recipe corpus
// (test/fixtures/recipe_inference_gold.json, rules at its top). The titles,
// ingredients, steps and times come from the corpus gold the backend keeps.
// Prints precision and coverage per field on tune and holdout, and the tags
// a person still types or removes per import, before and after.

const _corpusGold = '../backend/internal/services/testdata/recipes/gold';

/// Lowest scores the holdout may fall to. Raise one when the rules get
/// better; never lower it.
const _floors = <String, double>{
  'meal precision': 0.95,
  'meal coverage': 0.85,
  'cuisine precision': 0.95,
  'cuisine coverage': 0.8,
  'time precision': 0.95,
  'time coverage': 0.95,
};

class _Case {
  _Case(this.id, this.label, this.page);
  final String id;
  final Map<String, dynamic> label;
  final Map<String, dynamic> page;

  bool get holdout => RegExp(r'[02468]$').hasMatch(id);
  List<String> get meals => (label['meal'] as List).cast<String>();
  List<String> get cuisines => (label['cuisine'] as List).cast<String>();
  bool get cuisineOptional => label['cuisine_optional'] == true;
  int? get total => page['total_minutes'] as int?;

  /// The time the page states: its total, else prep and cook when it gives
  /// both and no total.
  int? get minutes {
    if (total != null) return total;
    final prep = page['prep_minutes'] as int?;
    final cook = page['cook_minutes'] as int?;
    return prep != null && cook != null ? prep + cook : null;
  }

  /// The time tag a person would add: quick for a dish (not a drink or a
  /// sauce) done in 30 minutes or less.
  String? get wantedTime => minutes != null &&
          minutes! <= 30 &&
          !meals.contains('drink') &&
          !meals.contains('other')
      ? 'quick'
      : null;
}

class _Score {
  int cases = 0, wanted = 0, guessed = 0, right = 0;
  String get precision =>
      guessed == 0 ? 'n/a' : '${(100 * right / guessed).toStringAsFixed(1)}%';
  String get coverage =>
      wanted == 0 ? 'n/a' : '${(100 * right / wanted).toStringAsFixed(1)}%';
  double get precisionValue => guessed == 0 ? 1 : right / guessed;
  double get coverageValue => wanted == 0 ? 0 : right / wanted;
}

String _key(RecipeTagConcept concept) =>
    concept == RecipeTagConcept.middleEastern ? 'middle_eastern' : concept.name;

void main() {
  final labels = (jsonDecode(
          File('test/fixtures/recipe_inference_gold.json').readAsStringSync())
      as Map<String, dynamic>)['recipes'] as List;
  final cases = [
    for (final label in labels.cast<Map<String, dynamic>>())
      _Case(
        label['id'] as String,
        label,
        jsonDecode(File('$_corpusGold/${label['id']}.json').readAsStringSync())
            as Map<String, dynamic>,
      ),
  ];

  test('the gold set covers at least 120 recipes in five languages', () {
    expect(cases.length, greaterThanOrEqualTo(120));
    expect(cases.where((c) => c.holdout).length, greaterThan(50));
    for (final c in cases) {
      expect(c.page['is_recipe'], isTrue, reason: c.id);
      expect(c.meals, isNotEmpty, reason: c.id);
    }
  });

  test('inferred tags against the gold set', () {
    final scores = <String, _Score>{};
    _Score score(String split, String field) =>
        scores.putIfAbsent('$split $field', _Score.new);
    var tapsBefore = 0, tapsAfter = 0;
    final misses = <String>[];

    for (final c in cases) {
      final ingredients = [
        for (final line in (c.page['ingredients'] as List).cast<Map>())
          (line['name'] as String? ?? '').isNotEmpty
              ? line['name'] as String
              : line['raw'] as String? ?? '',
      ];
      final guesses = inferRecipeTags(
        title: c.page['title'] as String,
        ingredients: ingredients,
        steps: (c.page['steps'] as List).cast<String>(),
        totalMinutes: c.total,
        prepMinutes: c.page['prep_minutes'] as int?,
        cookMinutes: c.page['cook_minutes'] as int?,
      );
      final split = c.holdout ? 'holdout' : 'tune';

      // Each field: what the person wants (null: no tag), what they accept
      // without touching it, and whether a missing guess costs them a tag.
      void field(String name, RecipeTagGuess? guess, List<String> accepted,
          {required bool wanted}) {
        final s = score(split, name);
        s.cases++;
        if (wanted) s.wanted++;
        if (wanted) tapsBefore++;
        if (guess == null) {
          if (wanted) tapsAfter++;
          return;
        }
        if (accepted.contains(_key(guess.concept))) {
          // Optional and fair: costs nothing, counts neither way.
          if (!wanted) return;
          s.guessed++;
          s.right++;
          return;
        }
        s.guessed++;
        // A wrong tag: one tap to remove it, one more to type the right one.
        tapsAfter += wanted ? 2 : 1;
        misses.add('${c.id} $name: ${_key(guess.concept)} '
            '(want ${accepted.isEmpty ? 'none' : accepted.join('/')}) '
            'from ${guess.evidence.join(', ')}');
      }

      final mealWanted = !c.meals.contains('other');
      field('meal', guesses.meal, c.meals, wanted: mealWanted);
      field('cuisine', guesses.cuisine, c.cuisines,
          wanted: c.cuisines.isNotEmpty && !c.cuisineOptional);
      final time = c.wantedTime;
      field('time', guesses.time, [if (time != null) time],
          wanted: time != null);
    }

    final out = StringBuffer('\nfield     split    cases wanted guessed right '
        'precision coverage\n');
    for (final name in ['meal', 'cuisine', 'time']) {
      for (final split in ['tune', 'holdout']) {
        final s = score(split, name);
        out.writeln('${name.padRight(9)} ${split.padRight(8)} '
            '${'${s.cases}'.padLeft(5)} ${'${s.wanted}'.padLeft(6)} '
            '${'${s.guessed}'.padLeft(7)} ${'${s.right}'.padLeft(5)} '
            '${s.precision.padLeft(9)} ${s.coverage.padLeft(8)}');
      }
    }
    out.writeln('tags typed or removed per import: before '
        '${(tapsBefore / cases.length).toStringAsFixed(2)}, after '
        '${(tapsAfter / cases.length).toStringAsFixed(2)} '
        '($tapsBefore to $tapsAfter over ${cases.length} imports)');
    if (misses.isNotEmpty) out.writeln('wrong:\n  ${misses.join('\n  ')}');
    // ignore: avoid_print
    print(out);

    for (final MapEntry(:key, value: floor) in _floors.entries) {
      final [name, measure] = key.split(' ');
      final s = score('holdout', name);
      final value = measure == 'precision' ? s.precisionValue : s.coverageValue;
      expect(value, greaterThanOrEqualTo(floor), reason: 'holdout $key');
    }
  });
}
