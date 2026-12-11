import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/recipe_quantity.dart';

// Scores formatAmount against amounts written the way a cook writes them
// (test/fixtures/scaling/gold.json). Prints the accuracy and every miss;
// the floor only goes up.
const _floor = 0.46;

void main() {
  test('scaled amounts read the way a cook writes them', () {
    final gold = jsonDecode(
      File('test/fixtures/scaling/gold.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final cases = (gold['cases'] as List).cast<Map<String, dynamic>>();
    final misses = <String>[];
    for (final c in cases) {
      final servings = (c['servings'] as List).cast<int>();
      final got = formatAmount(
        (c['quantity'] as num).toDouble(),
        c['unit'] as String,
        scale: servings[1] / servings[0],
        locale: c['locale'] as String,
      );
      if (got != c['want']) {
        misses.add(
          '${c['locale']} ${c['quantity']} ${c['unit']} '
          '${servings[0]}->${servings[1]}: want "${c['want']}", got "$got"',
        );
      }
    }
    final right = cases.length - misses.length;
    final accuracy = right / cases.length;
    // ignore: avoid_print
    print(
      'scaling gold: $right/${cases.length} '
      '(${(accuracy * 100).toStringAsFixed(1)}%)\n${misses.join('\n')}',
    );
    expect(cases.length, greaterThanOrEqualTo(60));
    expect(accuracy, greaterThanOrEqualTo(_floor));
  });
}
