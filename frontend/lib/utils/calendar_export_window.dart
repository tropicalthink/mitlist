/// The days the calendar export covers: from the first of the month three
/// months back to the last day of the month eight months ahead, a year in
/// all (one calendar read covers at most 366 days, so the 15 months asked
/// for before were refused). [to] is the last day included.
({DateTime from, DateTime to}) calendarExportWindow(DateTime now) => (
      from: DateTime(now.year, now.month - 3, 1),
      to: DateTime(now.year, now.month + 9, 0),
    );
