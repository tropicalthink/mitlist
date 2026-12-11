import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/utils/chore_next_due.dart';

Chore _chore(String frequency, {int interval = 1, DateTime? start}) => Chore(
      id: 'c',
      groupId: 'g',
      name: 'Bills',
      rotationType: 'schedule',
      frequency: frequency,
      periodInterval: interval,
      startDate: start,
      isActive: true,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

void main() {
  // As the server counts it (choreschedule TestNextDueForRuleMonthEnd): a
  // month without the day falls on its last day, not in the month after.
  group('month end', () {
    test('monthly from the 31st', () {
      expect(nextChoreDue(DateTime(2026, 10, 31, 9), _chore('monthly')),
          DateTime(2026, 11, 30, 9));
    });

    test('into February', () {
      expect(nextChoreDue(DateTime(2027, 1, 31, 9), _chore('monthly')),
          DateTime(2027, 2, 28, 9));
    });

    test('every two months', () {
      expect(
          nextChoreDue(
              DateTime(2026, 12, 31, 9), _chore('monthly', interval: 2)),
          DateTime(2027, 2, 28, 9));
    });

    test('back to the start day', () {
      expect(
          nextChoreDue(DateTime(2026, 11, 30, 9),
              _chore('monthly', start: DateTime(2026, 10, 31, 9))),
          DateTime(2026, 12, 31, 9));
    });

    test('yearly from Feb 29', () {
      expect(nextChoreDue(DateTime(2028, 2, 29, 9), _chore('yearly')),
          DateTime(2029, 2, 28, 9));
    });
  });
}
