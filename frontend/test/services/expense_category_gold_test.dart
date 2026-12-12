import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/grocery_expense_category_service.dart';

/// The category guess on realistic household descriptions in the app's five
/// languages (test/fixtures/expense_category_gold.jsonl). "tune" rows were
/// written with the word table; "holdout" rows were written after it, and
/// the table is not to be tuned on them. "other" rows must
/// get no guess: a confident wrong category is worse than none. The grocery
/// resolver is left out (it needs the bundled catalog), so this measures the
/// words and store names alone; the floors only go up.
void main() {
  test('expense category guesses on the gold set', () async {
    final rows = File('test/fixtures/expense_category_gold.jsonl')
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .map((l) => jsonDecode(l) as Map<String, dynamic>)
        .toList();
    final service = GroceryExpenseCategoryService.withResolver(
        (text, groupId) async => null);

    final right = <String, int>{};
    final wrong = <String, int>{};
    final total = <String, int>{};
    final misses = <String>[];
    for (final row in rows) {
      final split = row['split'] as String;
      final expected = row['category'] as String;
      final guess = await service.suggest(row['text'] as String, 'g');
      total[split] = (total[split] ?? 0) + 1;
      if ((guess ?? 'other') == expected) {
        right[split] = (right[split] ?? 0) + 1;
      } else {
        if (guess != null) wrong[split] = (wrong[split] ?? 0) + 1;
        misses.add('$split ${row['text']} (${row['lang']}): $guess, '
            'want $expected');
      }
    }
    double rate(String split) => (right[split] ?? 0) / total[split]!;
    // ignore: avoid_print
    print([
      for (final split in total.keys)
        'expense category gold $split: ${right[split] ?? 0}/${total[split]} '
            'right (${(rate(split) * 100).toStringAsFixed(1)}%), '
            '${wrong[split] ?? 0} confident wrong',
      ...misses,
    ].join('\n'));
    expect(rate('tune'), greaterThanOrEqualTo(0.95));
    expect(rate('holdout'), greaterThanOrEqualTo(0.50));
    expect(wrong['tune'] ?? 0, lessThanOrEqualTo(1));
    expect(wrong['holdout'] ?? 0, lessThanOrEqualTo(3));
  });
}
