import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/recipe_inference.dart';

// Scores inferRecipeTags on held-out recipes from sites the rules were not
// written against (test/fixtures/recipe_inference_heldout.json, rules at its
// top). Each recipe carries its title, ingredient lines as written and the
// times its page states; no method text. Prints precision and coverage per
// field; the floors only go up.
//
// Sealed half: recipes whose id ends in an even number are scored but never
// shown. Only their aggregate is printed; wrong guesses and missing guesses
// are listed for the seen half (odd ids) alone, so fixes are made from it and
// the sealed score stays an honest held-out number.

/// Lowest held-out scores. Raise one when the rules get better; never lower
/// it.
const _floors = <String, double>{
  'meal precision': 0.83,
  'meal coverage': 0.73,
  'cuisine precision': 0.81,
  'cuisine coverage': 0.66,
  'time precision': 1.0,
  'time coverage': 0.97,
};

class _Score {
  int cases = 0, wanted = 0, guessed = 0, right = 0;
  double get precision => guessed == 0 ? 1 : right / guessed;
  double get coverage => wanted == 0 ? 0 : right / wanted;
  String percent(double v) => '${(100 * v).toStringAsFixed(1)}%';
}

bool _sealed(String id) => int.parse(id.split('-').last).isEven;

String _key(RecipeTagConcept concept) =>
    concept == RecipeTagConcept.middleEastern ? 'middle_eastern' : concept.name;

void main() {
  final recipes = ((jsonDecode(
    File('test/fixtures/recipe_inference_heldout.json').readAsStringSync(),
  ) as Map<String, dynamic>)['recipes'] as List)
      .cast<Map<String, dynamic>>();

  test('the held-out set covers at least 80 recipes in five languages', () {
    expect(recipes.length, greaterThanOrEqualTo(80));
    expect(recipes.map((r) => r['lang']).toSet(), hasLength(5));
    for (final r in recipes) {
      expect(r['meal'] as List, isNotEmpty, reason: r['id'] as String);
    }
  });

  test('inferred tags against the held-out set', () {
    Map<String, _Score> fields() => {
          for (final name in ['meal', 'cuisine', 'time']) name: _Score(),
        };
    final halves = {'seen': fields(), 'sealed': fields(), 'all': fields()};
    final misses = <String>[];
    final unguessed = <String>[];

    for (final r in recipes) {
      final id = r['id'] as String;
      final sealed = _sealed(id);
      final meals = (r['meal'] as List).cast<String>();
      final cuisines = (r['cuisine'] as List).cast<String>();
      final total = r['total_minutes'] as int?;
      final prep = r['prep_minutes'] as int?;
      final cook = r['cook_minutes'] as int?;
      final guesses = inferRecipeTags(
        title: r['title'] as String,
        ingredients: (r['ingredients'] as List).cast<String>(),
        totalMinutes: total,
        prepMinutes: prep,
        cookMinutes: cook,
      );

      // As in recipe_inference_gold_test.dart: a fair optional guess counts
      // neither way; any other guess not in the label is wrong.
      void field(String name, RecipeTagGuess? guess, List<String> accepted,
          {required bool wanted}) {
        final tallies = [
          halves['all']![name]!,
          halves[sealed ? 'sealed' : 'seen']![name]!,
        ];
        for (final s in tallies) {
          s.cases++;
          if (wanted) s.wanted++;
        }
        if (guess == null) {
          if (wanted && !sealed) {
            unguessed.add('$id $name: want ${accepted.join('/')}');
          }
          return;
        }
        final right = accepted.contains(_key(guess.concept));
        if (right && !wanted) return;
        for (final s in tallies) {
          s.guessed++;
          if (right) s.right++;
        }
        if (right || sealed) return;
        misses.add('$id $name: ${_key(guess.concept)} '
            '(want ${accepted.isEmpty ? 'none' : accepted.join('/')}) '
            '"${r['title']}" from ${guess.evidence.join(', ')}');
      }

      field('meal', guesses.meal, meals, wanted: !meals.contains('other'));
      field('cuisine', guesses.cuisine, cuisines,
          wanted: cuisines.isNotEmpty && r['cuisine_optional'] != true);
      final minutes =
          total ?? (prep != null && cook != null ? prep + cook : null);
      final quick = minutes != null &&
          minutes <= 30 &&
          !meals.contains('drink') &&
          !meals.contains('other');
      field('time', guesses.time, [if (quick) 'quick'], wanted: quick);
    }

    final out = StringBuffer('\nheld-out         cases wanted guessed right '
        'precision coverage\n');
    halves.forEach((half, scores) {
      scores.forEach((name, s) {
        out.writeln('${'$half $name'.padRight(16)} ${'${s.cases}'.padLeft(5)} '
            '${'${s.wanted}'.padLeft(6)} ${'${s.guessed}'.padLeft(7)} '
            '${'${s.right}'.padLeft(5)} ${s.percent(s.precision).padLeft(9)} '
            '${s.percent(s.coverage).padLeft(8)}');
      });
    });
    if (misses.isNotEmpty) {
      out.writeln('seen wrong:\n  ${misses.join('\n  ')}');
    }
    if (unguessed.isNotEmpty) {
      out.writeln('seen no guess:\n  ${unguessed.join('\n  ')}');
    }
    // ignore: avoid_print
    print(out);

    for (final MapEntry(:key, value: floor) in _floors.entries) {
      final [name, measure] = key.split(' ');
      final s = halves['all']![name]!;
      final value = measure == 'precision' ? s.precision : s.coverage;
      expect(value, greaterThanOrEqualTo(floor), reason: 'held-out $key');
    }
  });
}
