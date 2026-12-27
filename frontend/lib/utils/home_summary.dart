import 'package:collection/collection.dart';

import '../models/chore_models.dart';
import '../models/finance_models.dart';
import '../models/list_models.dart';
import '../models/pinwall_models.dart';
import 'calendar_days.dart';
import 'chore_day.dart';

// What Home summarises for the signed-in member, computed from the household's
// cached data. Needs you, its count tiles, the board's index card and the nav
// badge all count through these, so no two surfaces disagree.

/// The caller's open chores due today, and the ones from the days before
/// (oldest first), as the Chores tab has them under "Your turn": not
/// somebody else's turn, nor a chore put away, nor one that has waited so
/// long that it is for whoever gets to it.
({List<CurrentChore> overdue, List<CurrentChore> dueToday}) choresOnMe(
  Iterable<CurrentChore> chores,
  DateTime now,
) {
  final today = DateTime(now.year, now.month, now.day);
  // The next calendar day: 24 hours is a day too far or short where clocks
  // change.
  final tomorrow = addDays(today, 1);
  final overdue = <CurrentChore>[];
  final dueToday = <CurrentChore>[];
  for (final c in chores) {
    final due = c.pendingAssignment?.dueDate;
    if (due == null ||
        !c.turnOpen ||
        chorePlaceOf(c, now) != ChorePlace.yours) {
      continue;
    }
    if (due.isBefore(today)) {
      overdue.add(c);
    } else if (due.isBefore(tomorrow)) {
      dueToday.add(c);
    }
  }
  overdue.sort((a, b) =>
      a.pendingAssignment!.dueDate!.compareTo(b.pendingAssignment!.dueDate!));
  return (overdue: overdue, dueToday: dueToday);
}

/// The caller's net position in cents: positive when owed, negative when
/// owing. Summing every member's total would always give zero, so only the
/// caller's own entry counts. The summary only has entries for members with
/// money activity, so [hasExpenses] false means nothing has been recorded,
/// which is not the same as everyone being square.
({int cents, bool hasExpenses}) myBalance(
  FinanceSummary? summary,
  String? userId,
) {
  final cents =
      summary?.balances.firstWhereOrNull((b) => b.userId == userId)?.total ?? 0;
  return (
    cents: cents,
    hasExpenses: summary != null && summary.balances.isNotEmpty,
  );
}

/// The payments the caller should make, skipping any pair that already has a
/// settlement waiting for confirmation or not counted yet (the Money tab
/// hides those too, so nobody settles twice). Other members' debts are theirs, not the caller's.
List<ReimbursementSuggestion> debtsToSettle(
  FinanceSummary? summary,
  Iterable<Settlement> settlements,
  String? userId,
) {
  if (summary == null || userId == null) return const [];
  final pending = {
    for (final s in settlements)
      if (s.coversDebt) '${s.fromUserId}>${s.toUserId}',
  };
  return summary.reimbursements
      .where((r) => r.fromUserId == userId)
      .where((r) => !pending.contains('${r.fromUserId}>${r.toUserId}'))
      .toList();
}

/// The largest of the caller's [debtsToSettle].
ReimbursementSuggestion? largestDebt(
  FinanceSummary? summary,
  Iterable<Settlement> settlements,
  String? userId,
) =>
    debtsToSettle(summary, settlements, userId)
        .sorted((a, b) => b.amount.compareTo(a.amount))
        .firstOrNull;

/// Unchecked items across the household's active lists, and the list in use:
/// of those with something open, the one a line was last added to, ticked or
/// changed on. An old list nobody finished may have more on it; it is not
/// the one the household shops from. Counts come from the local item cache
/// (the same source as the Lists tab's "N left").
({int open, int total, ItemList? inUse, int inUseOpen}) openListItems(
  Iterable<ItemList> lists,
  Map<String, ListCounts> counts,
) {
  var open = 0;
  var total = 0;
  ItemList? inUse;
  var inUseOpen = 0;
  DateTime? newest;
  for (final list in lists) {
    if (list.isArchived) continue;
    final c = counts[list.id];
    if (c == null) continue;
    open += c.open;
    total += c.total;
    final touched = listLastTouched(list, c);
    if (c.open > 0 && (newest == null || touched.isAfter(newest))) {
      inUse = list;
      inUseOpen = c.open;
      newest = touched;
    }
  }
  return (open: open, total: total, inUse: inUse, inUseOpen: inUseOpen);
}

/// When anybody last did something on [list]: its newest line, or the list's
/// own last change (its name), which no line moves.
DateTime listLastTouched(ItemList list, ListCounts? counts) {
  final line = counts?.touched;
  return line != null && line.isAfter(list.updatedAt) ? line : list.updatedAt;
}

/// Pinwall notes with a reminder set for later today, soonest first.
List<PinwallPost> remindersLaterToday(
  Iterable<PinwallPost> posts,
  DateTime now,
) {
  final tomorrow = addDays(now, 1);
  return posts.where((p) {
    final at = p.remindAt?.toLocal();
    return at != null && !at.isBefore(now) && at.isBefore(tomorrow);
  }).sorted((a, b) => a.remindAt!.compareTo(b.remindAt!));
}
