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
