import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/utils/chore_next_due.dart';

Chore _chore(String frequency,
        {int interval = 1,
        DateTime? start,
        String name = 'Bills',
        List<String> days = const []}) =>
    Chore(
      id: 'c',
      groupId: 'g',
      name: name,
      rotationType: 'schedule',
      frequency: frequency,
      periodInterval: interval,
      periodConfig: days,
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

  // choreschedule.JustDone. The turn was Wednesday the 7th's.
  group('done late', () {
    final wednesday = DateTime(2027, 4, 7, 9);
    DateTime? after(DateTime done, Chore chore) =>
        nextChoreDue(done, chore, turnDue: wednesday);
    final kitchen =
        _chore('weekly', name: 'Clean the kitchen', days: ['wednesday']);

    test('on Sunday, it is not due again on Wednesday', () {
      expect(after(DateTime(2027, 4, 11, 20), kitchen)!.day, 21);
    });

    test('a day late, it keeps its day', () {
      expect(after(DateTime(2027, 4, 8, 20), kitchen)!.day, 14);
    });

    test('the bins are fetched on Wednesday all the same', () {
      final bins =
          _chore('weekly', name: 'Take out the bins', days: ['wednesday']);
      expect(after(DateTime(2027, 4, 11, 20), bins)!.day, 14);
    });

    test('twice a week is twice a week', () {
      final twice = _chore('weekly', name: 'Vacuum', days: [
        'monday',
        'wednesday',
      ]);
      expect(after(DateTime(2027, 4, 11, 20), twice)!.day, 12);
    });
  });
}
