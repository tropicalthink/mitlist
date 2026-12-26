/// The calendar's three ways of showing days, and the days each asks for.
enum CalendarView { week, month, agenda }

/// The view the person left the calendar in ([name] as kept under
/// [calendarViewPref]).
CalendarView calendarViewNamed(String? name) => switch (name) {
      'month' => CalendarView.month,
      'agenda' => CalendarView.agenda,
      _ => CalendarView.week,
    };

const calendarViewPref = 'calendar_view_mode';

/// The days [view] shows around [day], both ends included. [firstWeekday] is
/// the language's first day of a week, 1 (Monday) to 7.
({DateTime from, DateTime to}) calendarWindow(
    CalendarView view, DateTime day, int firstWeekday) {
  switch (view) {
    case CalendarView.month:
      return (
        from: DateTime(day.year, day.month, 1),
        to: DateTime(day.year, day.month + 1, 0),
      );
    case CalendarView.agenda:
      final from = DateTime(day.year, day.month, day.day);
      return (from: from, to: DateTime(from.year, from.month, from.day + 120));
    case CalendarView.week:
      // Dart's % is never negative.
      final back = (day.weekday - firstWeekday) % 7;
      final from = DateTime(day.year, day.month, day.day - back);
      return (from: from, to: DateTime(from.year, from.month, from.day + 6));
  }
}
