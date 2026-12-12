import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/utils/calendar_days.dart';

// A day is not always 24 hours where clocks change. These dates straddle the
// European changes of 2026 (29 March, 25 October) and the US ones (8 March,
// 1 November): run under such a zone (TZ=Europe/Amsterdam or
// TZ=America/New_York) to cover the gap. In UTC every day is 24 hours.
void main() {
  test('days between two dates count calendar days', () {
    // 29 March (Europe) and 8 March (US) are 23 hours long.
    for (final (a, b) in [
      (DateTime(2026, 3, 29), DateTime(2026, 3, 30)),
      (DateTime(2026, 3, 8), DateTime(2026, 3, 9)),
      (DateTime(2026, 10, 25), DateTime(2026, 10, 26)),
      (DateTime(2026, 11, 1), DateTime(2026, 11, 2)),
    ]) {
      expect(daysBetween(a, b), 1, reason: '$a to $b');
      expect(daysBetween(b, a), -1, reason: '$b to $a');
    }
    expect(daysBetween(DateTime(2026, 3, 27, 23), DateTime(2026, 3, 30, 1)), 3);
    expect(daysBetween(DateTime(2026, 3, 30), DateTime(2026, 3, 30, 23)), 0);
  });

  test('stepping weeks lands on the same weekday at midnight', () {
    for (var day = DateTime(2026, 1, 4);
        day.year == 2026;
        day = addDays(day, 7)) {
      expect(day.weekday, DateTime.sunday, reason: '$day');
      expect(day.hour, 0, reason: '$day');
      final back = addDays(day, -7);
      expect(back.weekday, DateTime.sunday, reason: '$day minus a week');
      expect(back.hour, 0, reason: '$day minus a week');
    }
  });

  test("a week's days are its seven calendar days", () {
    final days = [
      for (var i = 0; i < 7; i++) addDays(DateTime(2026, 3, 29), i)
    ];
    expect([for (final d in days) d.day], [29, 30, 31, 1, 2, 3, 4]);
    final fall = [
      for (var i = 0; i < 7; i++) addDays(DateTime(2026, 10, 25), i)
    ];
    expect([for (final d in fall) d.day], [25, 26, 27, 28, 29, 30, 31]);
  });

  test('the week of a day starts on the Sunday on or before it', () {
    for (var day = DateTime(2026, 1, 1);
        day.year == 2026;
        day = DateTime(day.year, day.month, day.day + 1)) {
      final start = startOfSundayWeek(day);
      expect(start.weekday, DateTime.sunday, reason: '$day');
      expect(start.hour, 0, reason: '$day');
      expect(day.difference(start).inHours, lessThan(7 * 24 + 1),
          reason: '$day');
    }
  });

  test('a monthly chore finished on the 31st is next due at the month end', () {
    expect(nextChoreDueGuess(DateTime(2027, 1, 31, 10), 'monthly'),
        DateTime(2027, 2, 28, 10));
    expect(nextChoreDueGuess(DateTime(2028, 1, 31, 10), 'monthly'),
        DateTime(2028, 2, 29, 10));
    expect(nextChoreDueGuess(DateTime(2027, 3, 31, 10), 'monthly'),
        DateTime(2027, 4, 30, 10));
    expect(nextChoreDueGuess(DateTime(2026, 12, 31, 10), 'monthly'),
        DateTime(2027, 1, 31, 10));
    expect(nextChoreDueGuess(DateTime(2028, 2, 29, 10), 'yearly'),
        DateTime(2029, 2, 28, 10));
  });

  test('a daily chore keeps its hour across a clock change', () {
    // Europe: clocks go forward on 28 March 2027.
    expect(nextChoreDueGuess(DateTime(2027, 3, 27, 9), 'daily'),
        DateTime(2027, 3, 28, 9));
    expect(nextChoreDueGuess(DateTime(2027, 3, 25, 9), 'weekly'),
        DateTime(2027, 4, 1, 9));
  });
}
