import '../models/chore_models.dart';
import 'calendar_days.dart';

/// When the turn after one finished at [from] falls due, by the server's own
/// rule (`choreschedule.NextDueForRule`): the interval, the chosen weekdays,
/// the start date and date-only chores all count, so what the app says
/// matches the turn the server makes. Done before [turnDue] (the finished
/// turn's own day), it counts from that day, as the server does, so a turn
/// done early does not come back on its own day; and one done late does not
/// come back a day or two after ([_justDone]). Null for chores with no
/// schedule (none, manual, adaptive).
DateTime? nextChoreDue(DateTime from, Chore chore, {DateTime? turnDue}) {
  if (turnDue == null) return _dueAfter(from, chore);
  if (turnDue.isAfter(from)) return _dueAfter(turnDue.toLocal(), chore);
  final due = _dueAfter(from, chore);
  return due != null && _justDone(chore, from, due)
      ? _dueAfter(due, chore)
      : due;
}

/// Whether a turn on [due] comes too soon after the chore was done on
/// [done]: a weekly one with a day of its own, less than half its time later
/// (`choreschedule.JustDone`). What somebody comes to fetch keeps its day.
bool _justDone(Chore chore, DateTime done, DateTime due) =>
    chore.frequency == 'weekly' &&
    chore.periodConfig.length == 1 &&
    daysBetween(done, due) * 2 <
        7 * (chore.periodInterval < 1 ? 1 : chore.periodInterval) &&
    !isCollected(chore);

/// Whether [chore] is put out for somebody to fetch, on their day.
bool isCollected(Chore chore) =>
    chore.frequency == 'weekly' &&
    chore.periodConfig.isNotEmpty &&
    chore.name.toLowerCase().split(_betweenWords).any(_collectedWords.contains);

/// The server's own words and its way to part them (`choreschedule.Collected`),
/// so both keep the same chores to their day. Not asked of `ChoreCatalog`: the
/// first screen needs this, and the catalogue is a big table.
final _betweenWords = RegExp("[ \\-/,'’]");
const _collectedWords = {
  'bin', 'bins', 'trash', 'garbage', 'rubbish', 'müll', 'abfall', //
  'mülltonne', 'mülleimer', 'biomüll', 'restmüll', 'hausmüll', 'biotonne',
  'tonne', 'compost', 'kompost', 'wheelie', 'gft', 'vuilnis', 'afval', 'kliko',
  'poubelle', 'poubelles', 'ordures', 'basura', 'recycling', 'altpapier',
  'papiermüll', 'reciclaje',
};

DateTime? _dueAfter(DateTime from, Chore chore) {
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
      due = _plusMonths(base, interval, _anchorDay(base, start));
    case 'yearly':
      due = _plusMonths(base, 12 * interval, _anchorDay(base, start));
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

/// [d] moved by [months] onto [day], or the month's last day when it is
/// shorter: Oct 31 + 1 month is Nov 30, not Dec 1 (which skipped November),
/// as the server counts it (`choreschedule.addMonths`).
DateTime _plusMonths(DateTime d, int months, int day) {
  final first = DateTime.utc(d.year, d.month + months);
  final last = _daysIn(first.year, first.month);
  final dd = day > last ? last : day;
  return d.isUtc
      ? DateTime.utc(first.year, first.month, dd, d.hour, d.minute, d.second,
          d.millisecond, d.microsecond)
      : DateTime(first.year, first.month, dd, d.hour, d.minute, d.second,
          d.millisecond, d.microsecond);
}

/// The day of the month the chore falls on: [base]'s, or the start date's
/// when [base] is a short month's last day standing in for it, so a chore
/// started on the 31st returns to the 31st.
int _anchorDay(DateTime base, DateTime? start) {
  if (start != null &&
      start.day > base.day &&
      base.day == _daysIn(base.year, base.month)) {
    return start.day;
  }
  return base.day;
}

int _daysIn(int year, int month) => DateTime.utc(year, month + 1, 0).day;
