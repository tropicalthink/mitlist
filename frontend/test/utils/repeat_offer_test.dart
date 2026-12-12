import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/utils/repeat_offer.dart';

Expense _e(String d, int cents, DateTime date) => Expense(
      id: '$d${date.toIso8601String()}',
      groupId: 'g',
      payerId: 'me',
      amount: cents,
      baseAmount: cents,
      fxRate: 1,
      description: d,
      category: 'entertainment',
      currency: 'EUR',
      notes: '',
      date: date,
      createdAt: date,
    );

void main() {
  test('a bill added a month apart, about the same each time', () {
    final history = [
      _e('Netflix', 1299, DateTime(2026, 10, 12)),
      _e('netflix', 1299, DateTime(2026, 11, 11)),
      _e('Pizza', 2000, DateTime(2026, 11, 30)),
    ];
    expect(
        repeatRhythm('Netflix', DateTime(2026, 12, 11), history,
            amountCents: 1399),
        'monthly');
    expect(
        repeatRhythm('Netflix', DateTime(2026, 12, 11), history,
            amountCents: 2500),
        isNull,
        reason: 'a very different amount is not the same bill');
    expect(repeatRhythm('Netflix', DateTime(2026, 11, 20), history), isNull,
        reason: 'not due yet');
    expect(repeatRhythm('Pizza', DateTime(2026, 12, 11), history), isNull);
  });

  test('weekly, and the first charge after today', () {
    final history = [
      _e('Cleaner', 4000, DateTime(2026, 11, 27)),
      _e('Cleaner', 4000, DateTime(2026, 12, 4)),
    ];
    expect(repeatRhythm('Cleaner', DateTime(2026, 12, 11), history), 'weekly');
    expect(firstRepeatAfter(DateTime(2026, 12, 11), 'weekly'),
        DateTime(2026, 12, 18));
    expect(firstRepeatAfter(DateTime(2026, 12, 31), 'monthly'),
        DateTime(2027, 1, 31));
    expect(firstRepeatAfter(DateTime(2027, 1, 31), 'monthly'),
        DateTime(2027, 2, 28));
  });
}
