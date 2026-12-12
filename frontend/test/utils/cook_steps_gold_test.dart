// Scores cook mode's step timers and ingredient highlights against 250
// hand-labelled method steps in five languages (test/fixtures/cook_steps/,
// rules inside steps.json). Every score stays at or above floors.json; raise a
// floor when cook mode gets better, never lower one.
// COOK_STEPS_REPORT=1 prints every miss.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/utils/cook_mode.dart';

typedef _Span = ({int low, int? high});

class _Tally {
  int tp = 0, fp = 0, fn = 0;
  double get precision => tp + fp == 0 ? 1 : tp / (tp + fp);
  double get recall => tp + fn == 0 ? 1 : tp / (tp + fn);
}

List<_Span> _spans(List<dynamic> raw) => [
      for (final s in raw) (low: s[0] as int, high: s[1] as int?),
    ];

List<_Span> _timersFound(String text) => [
      for (final d in parseStepDurations(text))
        (low: d.low.inSeconds, high: d.high?.inSeconds),
    ];

void main() {
  final fixture =
      jsonDecode(File('test/fixtures/cook_steps/steps.json').readAsStringSync())
          as Map<String, dynamic>;
  final floors = jsonDecode(
          File('test/fixtures/cook_steps/floors.json').readAsStringSync())
      as Map<String, dynamic>;
  final recipes = fixture['recipes'] as Map<String, dynamic>;
  final report = Platform.environment['COOK_STEPS_REPORT'] != null;

  final timers = <String, _Tally>{};
  final mentions = <String, _Tally>{};
  final misses = <String>[];

  for (final step in fixture['steps'] as List<dynamic>) {
    final recipe = recipes[step['recipe']] as Map<String, dynamic>;
    final lang = recipe['lang'] as String;
    final names = (recipe['ingredients'] as List<dynamic>).cast<String>();
    final text = step['text'] as String;
    final where = '${step['recipe']}#${step['step']}';

    final t = timers.putIfAbsent(lang, _Tally.new);
    final wanted = _spans(step['timers'] as List<dynamic>);
    final allowed = _spans(step['timers_ok'] as List<dynamic>? ?? const []);
    for (final found in _timersFound(text)) {
      final i = wanted.indexOf(found);
      if (i >= 0) {
        t.tp++;
        wanted.removeAt(i);
      } else if (!allowed.any((a) => a.low == found.low)) {
        t.fp++;
        misses.add('timer+ $where $found');
      }
    }
    t.fn += wanted.length;
    for (final w in wanted) {
      misses.add('timer- $where $w');
    }

    final m = mentions.putIfAbsent(lang, _Tally.new);
    String key(int i) => names[i].trim().toLowerCase();
    final gold = {for (final i in step['mentions'] as List<dynamic>) key(i)};
    final ok = {
      for (final i in step['mentions_ok'] as List<dynamic>? ?? const [])
        key(i as int),
    };
    final ingredients = [
      for (var i = 0; i < names.length; i++)
        RecipeIngredient(id: '$i', recipeId: 'r', name: names[i]),
    ];
    final seen = <String, String>{};
    for (final hit in matchIngredients(text, ingredients)) {
      seen[hit.ingredient.name.trim().toLowerCase()] =
          text.substring(hit.start, hit.end);
    }
    final found = seen.keys.toSet();
    for (final f in found) {
      if (gold.contains(f)) {
        m.tp++;
      } else if (!ok.contains(f)) {
        m.fp++;
        misses.add('mention+ $where $f ("${seen[f]}")');
      }
    }
    for (final g in gold.difference(found)) {
      m.fn++;
      misses.add('mention- $where $g');
    }
  }

  String pct(double v) => (v * 100).toStringAsFixed(1);
  final board = StringBuffer('lang  timerP timerR  mentP  mentR\n');
  for (final lang in timers.keys) {
    final t = timers[lang]!, m = mentions[lang]!;
    board.writeln('$lang   ${pct(t.precision)}  ${pct(t.recall)}  '
        '${pct(m.precision)}  ${pct(m.recall)}');
  }
  // ignore: avoid_print
  print(board);
  if (report) {
    // ignore: avoid_print
    print(misses.join('\n'));
  }

  for (final lang in timers.keys) {
    final floor = floors[lang] as Map<String, dynamic>;
    final t = timers[lang]!, m = mentions[lang]!;
    test('$lang step timers hold their floors', () {
      expect(t.precision, greaterThanOrEqualTo(floor['timer_precision']));
      expect(t.recall, greaterThanOrEqualTo(floor['timer_recall']));
    });
    test('$lang ingredient highlights hold their floors', () {
      expect(m.precision, greaterThanOrEqualTo(floor['mention_precision']));
      expect(m.recall, greaterThanOrEqualTo(floor['mention_recall']));
    });
  }
}
