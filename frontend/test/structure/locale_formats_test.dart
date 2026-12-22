import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// plans/068: numbers, money and dates on screen follow the app's language
// ("1,5", "3,00 €", "8. Dez."). Hand-made formats are how English leaked into
// German screens ("€3.00", "1.5", "3.5 d"), so lib/ does not make them:
// - toStringAsFixed writes "1.5" in every language: use formatDecimal,
//   formatCurrency or amountInputText (utils/format_number.dart);
// - a DateFormat pattern with month or weekday names fixes English order and
//   words: use a skeleton (DateFormat.MMMd) instead;
// - a currency glyph glued to a number by hand ("€$x") ignores where the
//   language puts it: use formatCurrency.
//
// Sites that write text for a machine (a link, a field another parser reads)
// are counted here, file by file, so a new one fails until it is checked.
const _toStringAsFixedAllowed = <String, int>{
  // Canonical "12.34" handed to the expense sheet, which shows it in the
  // device's format.
  'lib/utils/app_link_intent.dart': 1,
  'lib/screens/shopping/shopping_trip_screen.dart': 1,
  'lib/screens/money/receipt_scan.dart': 2,
  // The advisory FX rate, put through the device's decimal point.
  'lib/sheets/expense_creation_sheet.dart': 2,
  // deviceDecimalText, which puts in the device's decimal point.
  'lib/utils/format_number.dart': 1,
  // Developer-only eval report.
  'lib/services/scan/resolution/eval_harness.dart': 2,
  // Recipe quantities: feat/064-meals replaces these with
  // utils/recipe_quantity.dart (locale aware); drop them from here then.
  'lib/models/recipe_models.dart': 1,
  'lib/utils/cook_mode.dart': 1,
  'lib/screens/recipes/recipe_creation_screen.dart': 1,
  'lib/screens/recipes/recipe_detail_screen.dart': 1,
};

Iterable<File> _libFiles() => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart'))
    .where((f) => !f.path.contains('/l10n/'))
    .where((f) => !f.path.endsWith('.g.dart'));

String _rel(File f) => f.path.replaceAll(r'\', '/');

Iterable<String> _codeLines(File f) =>
    f.readAsLinesSync().where((l) => !l.trimLeft().startsWith('//'));

void main() {
  test('no toStringAsFixed on text people read', () {
    final found = <String, int>{};
    for (final f in _libFiles()) {
      final n =
          _codeLines(f).where((l) => l.contains('toStringAsFixed(')).length;
      if (n > 0) found[_rel(f)] = n;
    }
    final unexpected = {
      for (final e in found.entries)
        if (e.value > (_toStringAsFixedAllowed[e.key] ?? 0)) e.key: e.value,
    };
    expect(unexpected, isEmpty,
        reason: 'Format numbers with formatDecimal / formatCurrency / '
            'amountInputText (utils/format_number.dart), or list a '
            'machine-read site in _toStringAsFixedAllowed with why.');
  });

  test('no DateFormat pattern with month or weekday names', () {
    final pattern = RegExp(r"DateFormat\(\s*'([^']*)'");
    final bad = <String>[];
    for (final f in _libFiles()) {
      for (final l in _codeLines(f)) {
        for (final m in pattern.allMatches(l)) {
          if (RegExp(r'MMM|EEE|LLL|a').hasMatch(m.group(1)!)) {
            bad.add('${_rel(f)}: ${l.trim()}');
          }
        }
      }
    }
    expect(bad, isEmpty,
        reason: 'Use a DateFormat skeleton (DateFormat.MMMd(locale)), '
            'which orders and names the parts per language.');
  });

  test('no currency glyph glued to a number by hand', () {
    final glued = RegExp(r"'[€£¥]\$|\$\{[^}]*\}\s?[€£]'|'\\\$\$\{");
    final bad = <String>[];
    for (final f in _libFiles()) {
      for (final l in _codeLines(f)) {
        if (glued.hasMatch(l)) bad.add('${_rel(f)}: ${l.trim()}');
      }
    }
    expect(bad, isEmpty, reason: 'Use formatCurrency.');
  });
}
