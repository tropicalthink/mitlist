import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/utils/month_spending.dart';

Expense _e(String d, String category, int cents, DateTime date, {int? base}) =>
    Expense(
      id: '$d-${date.toIso8601String()}',
      groupId: 'g',
      payerId: 'me',
      amount: cents,
      baseAmount: base ?? cents,
      fxRate: 1,
      description: d,
      category: category,
      currency: 'EUR',
      notes: '',
      date: date,
      createdAt: date,
    );

void main() {
  test('this month by category, against the month before', () {
    final s = monthSpending([
      _e('Lidl', 'groceries', 4000, DateTime(2026, 12, 3)),
      _e('Aldi', 'groceries', 2000, DateTime(2026, 12, 9)),
      _e('Rent', 'utilities', 90000, DateTime(2026, 12, 1)),
      _e('Pizza', 'dining', 3000, DateTime(2026, 11, 20)),
      _e('Lidl', 'groceries', 5000, DateTime(2026, 11, 2)),
      _e('Gift', 'birthday', 1500, DateTime(2026, 12, 5)),
      _e('Old', 'groceries', 9999, DateTime(2026, 10, 1)),
      _e('Hotel', 'other', 100, DateTime(2026, 12, 6), base: 12000),
    ], DateTime(2026, 12));

    expect(s.total, 4000 + 2000 + 90000 + 1500 + 12000);
    expect(s.previousTotal, 8000);
    expect([for (final c in s.categories) c.key],
        ['utilities', 'other', 'groceries', 'dining']);
    final groceries = s.categories.firstWhere((c) => c.key == 'groceries');
    expect(groceries.cents, 6000);
    expect(groceries.previousCents, 5000);
    expect(
        [for (final e in groceries.expenses) e.description], ['Aldi', 'Lidl']);
    final dining = s.categories.firstWhere((c) => c.key == 'dining');
    expect(dining.cents, 0, reason: 'spent on only last month, still listed');
    expect(s.categories.firstWhere((c) => c.key == 'other').cents, 13500,
        reason: 'an unknown category counts as other, in household money');
  });

  test('January compares with December', () {
    final s = monthSpending([
      _e('Rent', 'utilities', 100, DateTime(2026, 12, 1)),
    ], DateTime(2027, 1));
    expect(s.previousTotal, 100);
    expect(s.total, 0);
  });
}
