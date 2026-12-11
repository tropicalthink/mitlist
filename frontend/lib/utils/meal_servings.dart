import 'dart:math' as math;

import '../models/calendar_models.dart';
import 'household_availability.dart';

/// The hours a meal is usually eaten at, local time.
typedef MealHours = ({int fromHour, int untilHour});

const kMealHours = <String, MealHours>{
  'breakfast': (fromHour: 7, untilHour: 9),
  'lunch': (fromHour: 12, untilHour: 14),
  'dinner': (fromHour: 18, untilHour: 21),
};

/// Who is home for one meal, from the calendars the household shares.
class MealHome {
  /// Members home for the meal, in roster order: those who share a calendar
  /// and are free for most of it, and everyone who shares nothing.
  final List<String> home;

  /// Members away all day or busy for most of the meal, in roster order.
  final List<String> away;

  const MealHome({required this.home, required this.away});

  int get count => home.length;
  int get householdSize => home.length + away.length;
}

/// Who is home for [slot] on [day], from the household's calendar [events]
/// (as read with `include=external`) and its [roster] (active member ids,
/// in order). Someone who shares a calendar is away when they are away all
/// day or busy for more than half of the meal's hours; everyone else is
/// home. Null when nobody in the roster shares a calendar, the roster is
/// not known, or the slot has no usual hours: silence never says who is out.
MealHome? mealHome(
  DateTime day,
  String slot,
  Iterable<CalendarEvent> events,
  List<String> roster,
) {
  final hours = kMealHours[slot];
  if (hours == null || roster.isEmpty) return null;
  final sharing = {
    for (final e in events)
      if (e.type == CalendarEventType.externalEvent && e.external != null)
        e.external!.userId,
  };
  final sharers = [
    for (final id in roster)
      if (sharing.contains(id)) id,
  ];
  if (sharers.isEmpty) return null;
  final from = DateTime(day.year, day.month, day.day, hours.fromHour);
  final until = DateTime(day.year, day.month, day.day, hours.untilHour);
  final meal = until.difference(from);
  final out = {
    for (final m in whosAround(day, events, sharers))
      if (m.status == AroundStatus.away ||
          _overlap(m.busy, from, until) * 2 > meal)
        m.userId,
  };
  return MealHome(
    home: [
      for (final id in roster)
        if (!out.contains(id)) id,
    ],
    away: [
      for (final id in roster)
        if (out.contains(id)) id,
    ],
  );
}

/// Servings for a new meal: the household's [usual], but never more than the
/// people home when that is known and someone is; the people home when there
/// is no usual yet.
int? newMealServings(MealHome? home, {int? usual}) {
  if (home == null || home.count == 0) return usual;
  return usual == null ? home.count : math.min(usual, home.count);
}

Duration _overlap(List<BusyRange> busy, DateTime from, DateTime until) {
  var total = Duration.zero;
  for (final r in busy) {
    final s = r.start.isAfter(from) ? r.start : from;
    final e = r.end.isBefore(until) ? r.end : until;
    if (e.isAfter(s)) total += e.difference(s);
  }
  return total;
}
