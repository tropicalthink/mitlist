// Day arithmetic for screens that show weeks of dates. A day is not always
// 24 hours where clocks change, so these step by calendar days:
// `Duration(days: 7)` from a Sunday midnight in summer time lands on
// Saturday 23:00 in winter time.

/// [day]'s date moved by [days] days, at midnight.
DateTime addDays(DateTime day, int days) =>
    DateTime(day.year, day.month, day.day + days);

/// Calendar days from [from]'s date to [to]'s: 1 from Sunday to Monday even
/// when that Sunday is 23 hours long, where `difference().inDays` says 0.
int daysBetween(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day)
        .difference(DateTime.utc(from.year, from.month, from.day))
        .inDays;

/// The Sunday on or before [day], at midnight.
DateTime startOfSundayWeek(DateTime day) => addDays(day, -(day.weekday % 7));

/// [time] moved by [months] calendar months, keeping its day or the month's
/// last day when the month is shorter: Jan 31 + 1 month is Feb 28, where
/// `DateTime(y, m + 1, d)` rolls over to Mar 3.
DateTime addMonths(DateTime time, int months) {
  final lastDay = DateTime(time.year, time.month + months + 1, 0).day;
  return DateTime(
      time.year,
      time.month + months,
      time.day > lastDay ? lastDay : time.day,
      time.hour,
      time.minute,
      time.second);
}

/// When a chore of [frequency] finished at [now] is next due, as the
/// server's schedule counts it, for showing before the server has answered.
/// Days step by the calendar (a day across a clock change keeps its hour).
DateTime nextChoreDueGuess(DateTime now, String frequency) {
  DateTime plusDays(int days) => DateTime(
      now.year, now.month, now.day + days, now.hour, now.minute, now.second);
  switch (frequency) {
    case 'hourly':
      return now.add(const Duration(hours: 1));
    case 'daily':
      return plusDays(1);
    case 'weekly':
      return plusDays(7);
    case 'monthly':
      return addMonths(now, 1);
    case 'yearly':
      return addMonths(now, 12);
    default:
      return DateTime(now.year, now.month, now.day);
  }
}
