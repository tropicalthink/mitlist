import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/recipe_quantity.dart';

// Scores formatAmount on held-out lines from recipe sites the rules were not
// written against (test/fixtures/scaling/heldout.json). Each case lists every
// answer a careful cook would write. Prints the accuracy and every miss; the
// floor only goes up.
const _floor = 0.9;

/// Unit words to one key, from the shared unit contract, so "Tbsp" and
/// "tablespoons" compare equal. Words it does not list compare as written.
Map<String, String> _unitKeys() {
  final units = (jsonDecode(
    File('../contracts/recipes/units.json').readAsStringSync(),
  ) as Map<String, dynamic>)['units'] as List;
  return {
    for (final unit in units.cast<Map<String, dynamic>>())
      for (final form in (unit['forms'] as List).cast<String>())
        _word(form): unit['code'] as String,
  };
}

String _word(String w) => w.toLowerCase().replaceAll(RegExp(r'[.\s]'), '');

const _glyphs = {
  '⅛': '1/8',
  '¼': '1/4',
  '⅓': '1/3',
  '½': '1/2',
  '⅔': '2/3',
  '¾': '3/4',
};

/// "1½ Tbsp" and "1 1/2 tablespoons" both read "1 1/2 tbsp": fraction
/// glyphs spelled out, unit words keyed, nothing else touched.
String _normal(String text, Map<String, String> units) {
  var s = text.trim();
  _glyphs.forEach((glyph, ascii) {
    s = s.replaceAllMapped(
      RegExp('(\\d?)$glyph'),
      (m) => m[1]!.isEmpty ? ascii : '${m[1]} $ascii',
    );
  });
  final parts = s.split(RegExp(r'\s+'));
  final number = RegExp(r'^[\d.,/+-]+$');
  final amount = parts.takeWhile(number.hasMatch).join(' ');
  final unit = parts.skipWhile(number.hasMatch).join(' ');
  if (unit.isEmpty) return amount;
  return '$amount ${units[_word(unit)] ?? _word(unit)}';
}

void main() {
  test('held-out scaled amounts read the way a cook writes them', () {
    final units = _unitKeys();
    final cases = ((jsonDecode(
      File('test/fixtures/scaling/heldout.json').readAsStringSync(),
    ) as Map<String, dynamic>)['cases'] as List)
        .cast<Map<String, dynamic>>();
    final misses = <String>[];
    var ranges = 0, rangesRight = 0;
    for (final c in cases) {
      final servings = (c['servings'] as List).cast<int>();
      final want = (c['want'] as List).cast<String>();
      final got = formatAmount(
        (c['quantity'] as num).toDouble(),
        c['unit'] as String,
        scale: servings[1] / servings[0],
        locale: c['locale'] as String,
      );
      final right = want.any((w) => _normal(w, units) == _normal(got, units));
      if (c['quantity_max'] != null) {
        ranges++;
        if (right) rangesRight++;
      }
      if (!right) {
        misses.add(
          '${c['locale']} "${c['line']}" (${c['source']}) '
          '${servings[0]}->${servings[1]}: want "${want.join('" or "')}", '
          'got "$got"',
        );
      }
    }
    final right = cases.length - misses.length;
    final accuracy = right / cases.length;
    final single = cases.length - ranges;
    // ignore: avoid_print
    print(
      'scaling held-out: $right/${cases.length} '
      '(${(accuracy * 100).toStringAsFixed(1)}%); single amounts '
      '${right - rangesRight}/$single, ranges $rangesRight/$ranges '
      '(formatAmount takes one quantity)\n${misses.join('\n')}',
    );
    expect(cases.length, greaterThanOrEqualTo(60));
    expect(accuracy, greaterThanOrEqualTo(_floor));
  });
}
