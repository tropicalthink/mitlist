import 'package:collection/collection.dart';

import '../models/chore_models.dart';
import '../models/finance_models.dart';
import 'calendar_days.dart';

// Home follows the day. In the evening it also looks at tomorrow: the
// person's chores due tomorrow, and after dinner tomorrow's meal in place of
// tonight's. Times are the device's.

/// From this hour Home also shows tomorrow's chores.
const int kHomeEveningHour = 18;

/// From this hour "dinner" on Home means tomorrow's.
const int kHomeAfterDinnerHour = 20;

/// How many days ahead (today included) a repeating bill shows on Home.
const int kHomeBillDays = 3;

/// Whether Home looks at tomorrow at [now].
bool homeLooksAhead(DateTime now) => now.hour >= kHomeEveningHour;

/// The day whose meal Home shows at [now]: today, or tomorrow after dinner.
DateTime homeMealDay(DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  return now.hour >= kHomeAfterDinnerHour ? addDays(today, 1) : today;
}

/// The next moment Home's picture of the day changes (the evening, after
/// dinner, midnight), so an open Home redraws then.
DateTime nextHomeChange(DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  for (final hour in const [kHomeEveningHour, kHomeAfterDinnerHour]) {
    final at = DateTime(now.year, now.month, now.day, hour);
    if (at.isAfter(now)) return at;
  }
  return addDays(today, 1);
}

/// The caller's open chores due tomorrow, earliest first.
List<CurrentChore> choresOnMeTomorrow(
  Iterable<CurrentChore> chores,
  DateTime now,
) {
  final tomorrow = addDays(DateTime(now.year, now.month, now.day), 1);
  final after = addDays(tomorrow, 1);
  return chores
      .where((c) {
        final due = c.pendingAssignment?.dueDate?.toLocal();
        // An area is somebody's all week: its last day is no news.
        return !c.isArea &&
            c.assignedToMe &&
            due != null &&
            c.pendingAssignment?.status != 'completed' &&
            !due.isBefore(tomorrow) &&
            due.isBefore(after);
      })
      .sortedBy((c) => c.pendingAssignment!.dueDate!)
      .toList();
}

/// The household's next repeating bill due within [kHomeBillDays] (today
/// first), and in how many days.
({RecurringExpense bill, int inDays})? billDueSoon(
  Iterable<RecurringExpense> rules,
  DateTime now,
) {
  final today = DateTime(now.year, now.month, now.day);
  ({RecurringExpense bill, int inDays})? soonest;
  for (final rule in rules) {
    if (!rule.isActive) continue;
    final due = rule.nextDue.toLocal();
    final inDays = _calendarDaysFrom(today, due);
    if (inDays < 0 || inDays >= kHomeBillDays) continue;
    if (soonest == null || inDays < soonest.inDays) {
      soonest = (bill: rule, inDays: inDays);
    }
  }
  return soonest;
}

/// Calendar days from [from] to [to]'s day (UTC dates, so a day that changes
/// clocks still counts as one).
int _calendarDaysFrom(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day)
        .difference(DateTime.utc(from.year, from.month, from.day))
        .inDays;
