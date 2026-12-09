/// Day arithmetic for screens that show weeks of dates.

/// [day] moved by [days] days.
DateTime addDays(DateTime day, int days) => day.add(Duration(days: days));

/// The Sunday on or before [day], at midnight.
DateTime startOfSundayWeek(DateTime day) =>
    DateTime(day.year, day.month, day.day).subtract(Duration(days: day.weekday % 7));
