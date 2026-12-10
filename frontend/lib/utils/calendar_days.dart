// Day arithmetic for screens that show weeks of dates. A day is not always
// 24 hours where clocks change, so these step by calendar days:
// `Duration(days: 7)` from a Sunday midnight in summer time lands on
// Saturday 23:00 in winter time.

/// [day]'s date moved by [days] days, at midnight.
DateTime addDays(DateTime day, int days) =>
    DateTime(day.year, day.month, day.day + days);

/// The Sunday on or before [day], at midnight.
DateTime startOfSundayWeek(DateTime day) => addDays(day, -(day.weekday % 7));
