import 'package:collection/collection.dart';

import '../models/chore_models.dart';
import 'calendar_days.dart';
import 'chore_next_due.dart';

// What the Chores tab says, worked out from the household's chores: what is
// the reader's today, what waits for anyone, what the others did and what
// comes up. Pure, so the same answer counts the tab's badge and Home's rows.

/// Where a chore stands on the Chores tab.
enum ChorePlace {
  /// The reader's, today.
  yours,

  /// Waiting for whoever gets to it: nobody's on purpose, or somebody's turn
  /// that has waited longer than the chore's own round. Then it is no longer
  /// one person's debt but a thing in the house to be done.
  anyone,

  /// Anybody's in the days ahead, housemates' of today included.
  coming,

  /// After that, and what is done when it is needed.
  later,

  /// Not planned now.
  putAway,
}

/// How many days ahead [ChorePlace.coming] looks.
const kChoreDaysAhead = 7;

/// How many days a turn may wait before it is anyone's: once round, but at
/// least three days (a daily chore missed on a trip is not the house's) and
/// at most two weeks.
int choreGraceDays(Chore chore) {
  final interval = chore.periodInterval < 1 ? 1 : chore.periodInterval;
  final days = switch (chore.frequency) {
    'hourly' => 1,
    'daily' => interval,
    'weekly' => 7 * interval ~/ chore.periodConfig.length.clamp(1, 7),
    'monthly' => 30 * interval,
    'yearly' => 365,
    _ => 14,
  };
  return days.clamp(3, 14);
}

/// Where a turn due on [due] stands; null [due] is a chore without a day.
/// [held] says whether it is somebody's turn, [mine] whether the reader's.
ChorePlace placeOfTurn({
  required Chore chore,
  required DateTime? due,
  required bool held,
  required bool mine,
  required DateTime now,
}) {
  if (!chore.isActive) return ChorePlace.putAway;
  if (chore.frequency == 'adaptive') return ChorePlace.later;
  // Days until it is due, below zero once that has passed.
  final ahead = due == null ? 0 : daysBetween(now, due);
  if (ahead > kChoreDaysAhead) return ChorePlace.later;
  if (!held) return ahead <= 0 ? ChorePlace.anyone : ChorePlace.coming;
  if (-ahead > choreGraceDays(chore)) return ChorePlace.anyone;
  return mine && ahead <= 0 ? ChorePlace.yours : ChorePlace.coming;
}

/// [placeOfTurn] of an open turn as the household's chores hold it.
ChorePlace chorePlaceOf(CurrentChore c, DateTime now) => placeOfTurn(
      chore: c.chore,
      due: c.pendingAssignment?.dueDate ?? nextChoreDue(now, c.chore),
      held:
          c.pendingAssignment != null && c.pendingAssignment!.userId.isNotEmpty,
      mine: c.assignedToMe,
      now: now,
    );

/// The times [c] was done that the app knows of, oldest first, one done here
/// and not sent yet included. Without a server that tells them it is the
/// last one alone. [me] stands for whoever did it on this device.
List<TimeDone> choreTimesDone(CurrentChore c, {required String me}) {
  TimeDone? of(ChoreAssignment? turn) {
    final at = turn?.completedAt;
    if (at == null || turn!.status.toLowerCase() != 'completed') return null;
    final by = switch (turn.completedBy ?? turn.userId) {
      '' => me,
      final id => id,
    };
    return TimeDone(
      by: by,
      on: dateOnly(at),
      turnId: turn.id.startsWith('local-') ? null : turn.id,
      turnOf: turn.userId.isEmpty || turn.userId == by ? null : turn.userId,
    );
  }

  final marks = [...?c.marks];
  final last = of(c.lastAssignment);
  // Older than the marks go back, or from a server without them.
  if (last != null && marks.isEmpty) marks.add(last);
  if (of(c.pendingAssignment) case final here?) marks.add(here);
  return marks;
}

/// Who did [c] last and when, or null when nobody has yet.
TimeDone? choreLastDone(CurrentChore c, {required String me}) =>
    choreTimesDone(c, me: me).lastOrNull;

/// What one person did in the days looked at: each chore once, with how
/// often.
typedef PersonDid = ({
  String who,
  List<({String id, String name, int times})> chores,
});

/// Who did what since [from] (that day included) and before [until], in the
/// order of [people] and then whoever is not among them any more. Someone who
/// did nothing is not mentioned.
List<PersonDid> whoDidWhat(
  Iterable<CurrentChore> rows, {
  required String me,
  required DateTime from,
  DateTime? until,
  List<String> people = const [],
}) {
  final did = <String, Map<String, ({String id, String name, int times})>>{};
  for (final c in rows) {
    for (final done in choreTimesDone(c, me: me)) {
      if (done.on.isBefore(from)) continue;
      if (until != null && !done.on.isBefore(until)) continue;
      final theirs = did[done.by] ??= {};
      theirs[c.chore.id] = (
        id: c.chore.id,
        name: c.chore.name,
        times: (theirs[c.chore.id]?.times ?? 0) + 1,
      );
    }
  }
  final order = [
    ...people.where(did.containsKey),
    ...did.keys.where((id) => !people.contains(id)),
  ];
  return [
    for (final who in order)
      (who: who, chores: did[who]!.values.sortedBy<num>((c) => -c.times)),
  ];
}

/// Why a turn is somebody's, in the one reason that counts.
enum ChoreWhy {
  /// Passed on because someone is away, or moved out.
  away,
  left,

  /// Handed over by, or taken from, a housemate.
  given,
  taken,

  /// It has one person, always.
  always,

  /// It goes round.
  round,

  /// By how much everyone has done lately, by lot.
  least,
  lot,

  /// Nobody's in particular.
  nobody,
}

ChoreWhy choreWhy(CurrentChore c) {
  final turn = c.pendingAssignment;
  if (turn?.handedFrom != null) {
    switch (turn!.handedReason) {
      case 'away':
        return ChoreWhy.away;
      case 'leaving':
        return ChoreWhy.left;
      case 'given':
        return ChoreWhy.given;
      case 'taken':
        return ChoreWhy.taken;
    }
  }
  final chore = c.chore;
  if (chore.assignmentType == 'no-assignment') return ChoreWhy.nobody;
  if (chore.assignmentConfig.length == 1) return ChoreWhy.always;
  return switch (chore.assignmentType) {
    'who-least-did-first' => ChoreWhy.least,
    'random' => ChoreWhy.lot,
    _ => ChoreWhy.round,
  };
}

/// From how many waiting chores the tab offers to start again.
const kChoresPiledUp = 4;

/// A new day for each of [waiting], so that a week later everything has had
/// its turn: what comes round fastest first and today, the rest a little on
/// each day, by how big the jobs are. A chore somebody comes for (the bins)
/// keeps its own next day.
Map<String, DateTime> spreadFromToday(
  Iterable<({Chore chore, DateTime due})> waiting,
  DateTime now,
) {
  final days = <String, DateTime>{};
  final order = waiting.sorted((a, b) {
    final round = choreGraceDays(a.chore).compareTo(choreGraceDays(b.chore));
    return round != 0 ? round : a.due.compareTo(b.due);
  });
  const enough = 3;
  final load = List.filled(kChoreDaysAhead, 0);
  for (final (:chore, due: _) in order) {
    if (isCollected(chore)) {
      final next = nextChoreDue(now, chore);
      if (next != null) {
        days[chore.id] = next;
        continue;
      }
    }
    final effort = chore.effort ?? 2;
    var day = load.indexWhere((l) => l == 0 || l + effort <= enough);
    if (day < 0) day = load.indexOf(load.min);
    load[day] += effort;
    // Today until the day ends; later at this time of day.
    days[chore.id] = day == 0
        ? DateTime(now.year, now.month, now.day, 23, 59)
        : DateTime(now.year, now.month, now.day + day, now.hour, now.minute);
  }
  return days;
}

/// Who a new chore starts with, by the server's own rule (`lightestStart`):
/// whoever in [order] holds the least open work in [rows], the earlier one on
/// a tie, and nobody who is [away] on [due]. So the app names them before the
/// server has.
String? whoStarts(
  Iterable<CurrentChore> rows, {
  required List<String> order,
  required DateTime due,
  Iterable<MemberAway> away = const [],
}) {
  if (order.isEmpty) return null;
  final open = <String, int>{};
  for (final row in rows) {
    final turn = row.pendingAssignment;
    final holder = turn != null && row.turnOpen
        ? turn.userId
        : row.nextAssigneeUserId ?? '';
    open[holder] = (open[holder] ?? 0) + (row.chore.effort ?? 2);
  }
  final day = dateOnly(due);
  final gone = {
    for (final a in away)
      if (!day.isBefore(a.startsOn) && !day.isAfter(a.endsOn)) a.userId,
  };
  String? start;
  for (final id in order) {
    if (gone.contains(id)) continue;
    if (start == null || (open[id] ?? 0) < (open[start] ?? 0)) start = id;
  }
  return start ?? order.first;
}

/// The weekday with the least planned on it, from tomorrow on: where a new
/// weekly chore goes unless the person says another.
String lightestWeekday(Iterable<Chore> chores, DateTime now) {
  final load = {for (final day in choreWeekdays) day: 0};
  for (final c in chores) {
    if (!c.isActive || c.frequency != 'weekly') continue;
    for (final day in c.periodConfig) {
      if (load.containsKey(day)) load[day] = load[day]! + (c.effort ?? 2);
    }
  }
  final ahead = [
    for (var i = 1; i <= 7; i++) choreWeekdays[(now.weekday - 1 + i) % 7],
  ];
  return ahead.reduce((a, b) => load[b]! < load[a]! ? b : a);
}

/// A plan's words for the days of the week, Monday first.
const choreWeekdays = [
  'monday',
  'tuesday',
  'wednesday',
  'thursday',
  'friday',
  'saturday',
  'sunday',
];

/// Midnight of [d]'s day, where the reader is.
DateTime dateOnly(DateTime d) {
  final local = d.toLocal();
  return DateTime(local.year, local.month, local.day);
}
