import '../models/calendar_models.dart';
import '../models/chore_models.dart';
import '../models/cleaning_models.dart';
import 'area_week.dart';

/// [me]'s own areas of the plan [chores] hold as the calendar shows them: one
/// line where each week begins, for the days from [first] to [last]. The
/// server's list is the same (`Cleaning.WeeksOf`); this one knows what is
/// still on its way there.
List<CalendarEvent> cleaningWeeksOf(String me, List<CurrentChore> chores,
    {required DateTime first, required DateTime last}) {
  final plan = cleaningPlanOf(chores);
  if (plan == null) return const [];
  final names = {for (final c in chores) c.chore.id: c.chore.name};
  final open = {
    for (final c in chores)
      if (plan.area(c.chore.id) != null)
        c.chore.id: AreaWeek.of(c, plan, me: me),
  };

  CalendarEvent? line(DateTime on, List<String> mine, {bool done = false}) {
    if (mine.isEmpty || on.isBefore(first) || on.isAfter(last)) return null;
    return CalendarEvent(
      id: '${mine.first}-${on.toIso8601String()}',
      type: CalendarEventType.chore,
      title: [for (final id in mine) names[id] ?? ''].join(', '),
      date: on,
      groupId: plan.groupId,
      chore: CalendarChore(
        choreId: mine.first,
        assignmentId: '',
        userId: me,
        status: done ? 'completed' : 'pending',
        cleaningPlanId: plan.id,
      ),
    );
  }

  final now = [
    for (final area in plan.areas)
      if (open[area.id] case final week? when week.holders.contains(me)) week,
  ];
  final lines = [
    line(plan.weekOn, [for (final week in now) week.id],
        done: now.every((week) => week.done != null)),
  ];
  for (var ahead = 1;; ahead++) {
    final week = plan.week(ahead);
    if (week.on.isAfter(last)) break;
    lines.add(line(week.on, week.of(me)));
  }
  return lines.nonNulls.toList();
}
