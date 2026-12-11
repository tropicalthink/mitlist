import '../models/chore_models.dart';

/// When the turn after one finished at [from] falls due, by the server's own
/// rule (`choreschedule.NextDueForRule`): the interval, the chosen weekdays,
/// the start date and date-only chores all count, so what the app says
/// matches the turn the server makes. Done before [turnDue] (the finished
/// turn's own day), it counts from that day, as the server does, so a turn
/// done early does not come back on its own day. Null for chores with no
/// schedule (none, manual, adaptive).
DateTime? nextChoreDue(DateTime from, Chore chore, {DateTime? turnDue}) {
  if (turnDue != null && turnDue.isAfter(from)) from = turnDue.toLocal();
  final interval = chore.periodInterval <= 0 ? 1 : chore.periodInterval;
  final start = chore.startDate?.toLocal();
  final base = start != null && from.isBefore(start) ? start : from;
  final DateTime due;
  switch (chore.frequency) {
    case 'hourly':
      due = base.add(Duration(hours: interval));
    case 'daily':
      due = _plus(base, days: interval);
    case 'weekly':
      due = _nextWeekly(base, interval, chore.periodConfig);
    case 'monthly':
      due = _plus(base, months: interval);
    case 'yearly':
      due = _plus(base, years: interval);
    default:
      return null;
  }
  return chore.trackDateOnly ? DateTime(due.year, due.month, due.day) : due;
}

const _weekdays = {
  'monday': DateTime.monday,
  'tuesday': DateTime.tuesday,
  'wednesday': DateTime.wednesday,
  'thursday': DateTime.thursday,
  'friday': DateTime.friday,
  'saturday': DateTime.saturday,
  'sunday': DateTime.sunday,
};

/// The next chosen weekday after [from]: a later one in its week (weeks
/// start on Monday), else the first one in the week [interval] weeks on.
DateTime _nextWeekly(DateTime from, int interval, List<String> days) {
  final allowed = {
    for (final d in days)
      if (_weekdays[d] case final weekday?) weekday,
  };
  if (allowed.isEmpty) return _plus(from, days: 7 * interval);
  final sinceMonday = from.weekday - DateTime.monday;
  for (var i = 1; sinceMonday + i < 7; i++) {
    final candidate = _plus(from, days: i);
    if (allowed.contains(candidate.weekday)) return candidate;
  }
  final weekStart = _plus(from, days: 7 * interval - sinceMonday);
  for (var i = 0;; i++) {
    final candidate = _plus(weekStart, days: i);
    if (allowed.contains(candidate.weekday)) return candidate;
  }
}

/// Calendar arithmetic that keeps the wall-clock time, as Go's AddDate does
/// (a day is not always 24 hours).
DateTime _plus(DateTime d,
        {int years = 0, int months = 0, int days = 0}) =>
    d.isUtc
        ? DateTime.utc(d.year + years, d.month + months, d.day + days, d.hour,
            d.minute, d.second, d.millisecond, d.microsecond)
        : DateTime(d.year + years, d.month + months, d.day + days, d.hour,
            d.minute, d.second, d.millisecond, d.microsecond);
