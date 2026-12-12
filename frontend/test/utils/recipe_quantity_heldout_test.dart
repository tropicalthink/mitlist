import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/recipe_quantity.dart';

// Scores formatAmount on held-out lines from recipe sites the rules were not
// written against (test/fixtures/scaling/heldout.json). Each case lists every
// answer a careful cook would write. The floor only goes up.
//
// Sealed half: cases at even positions (1-based) are scored but never shown.
// Only their aggregate is printed, so fixes are made from the seen half (odd
// positions) and the sealed score stays an honest held-out number.
const _floor = 0.97;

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
/// glyphs spelled out, a range's en dash typed as a hyphen, unit words
/// keyed, nothing else touched.
String _normal(String text, Map<String, String> units) {
  var s = text.trim().replaceAll('–', '-');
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
    final halves = {'seen': _Tally(), 'sealed': _Tally()};
    for (final (i, c) in cases.indexed) {
      final half = halves[i.isEven ? 'seen' : 'sealed']!;
      final servings = (c['servings'] as List).cast<int>();
      final want = (c['want'] as List).cast<String>();
      final got = formatAmount(
        (c['quantity'] as num).toDouble(),
        c['unit'] as String,
        quantityMax: (c['quantity_max'] as num?)?.toDouble(),
        scale: servings[1] / servings[0],
        locale: c['locale'] as String,
      );
      final right = want.any((w) => _normal(w, units) == _normal(got, units));
      half.add(right: right, range: c['quantity_max'] != null);
      if (!right && identical(half, halves['seen'])) {
        misses.add(
          '${c['locale']} "${c['line']}" (${c['source']}) '
          '${servings[0]}->${servings[1]}: want "${want.join('" or "')}", '
          'got "$got"',
        );
      }
    }
    final all = halves['seen']! + halves['sealed']!;
    final accuracy = all.right / all.cases;
    // ignore: avoid_print
    print(
      'scaling held-out\n'
      '  seen   ${halves['seen']}\n'
      '  sealed ${halves['sealed']}\n'
      '  all    $all\n'
      'seen misses:\n  ${misses.join('\n  ')}',
    );
    expect(cases.length, greaterThanOrEqualTo(60));
    expect(accuracy, greaterThanOrEqualTo(_floor));
  });
}

class _Tally {
  int cases = 0, right = 0, ranges = 0, rangesRight = 0;

  void add({required bool right, required bool range}) {
    cases++;
    if (right) this.right++;
    if (range) {
      ranges++;
      if (right) rangesRight++;
    }
  }

  _Tally operator +(_Tally o) => _Tally()
    ..cases = cases + o.cases
    ..right = right + o.right
    ..ranges = ranges + o.ranges
    ..rangesRight = rangesRight + o.rangesRight;

  @override
  String toString() =>
      '$right/$cases (${(100 * right / cases).toStringAsFixed(1)}%); '
      'single ${right - rangesRight}/${cases - ranges}, '
      'ranges $rangesRight/$ranges';
}
