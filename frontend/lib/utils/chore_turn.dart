import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

import '../models/chore_models.dart';
import '../models/cleaning_models.dart';
import 'area_week.dart';
import 'calendar_days.dart';
import 'chore_day.dart';
import 'chore_next_due.dart';

/// A chore as the household has it now: whose turn it is, from which day, and
/// who did it before.
///
/// What was done or skipped here and has not reached the server yet counts as
/// the server will have it: the turn shown is the next one, the next
/// person's, due by the chore's own rule.
@immutable
class ChoreTurn {
  const ChoreTurn._({
    required this.current,
    required this.holder,
    required this.mine,
    required this.due,
    required this.ahead,
    required this.place,
    required this.over,
    required this.times,
    this.area,
  });

  /// [plan] is the household's cleaning plan, for an area of it.
  factory ChoreTurn.of(
    CurrentChore current, {
    required String? me,
    required DateTime now,
    CleaningPlan? plan,
  }) {
    final chore = current.chore;
    if (current.isArea) {
      final week = AreaWeek.of(current, plan, me: me);
      final mine = week.holders.contains(me);
      return ChoreTurn._(
        current: current,
        holder: mine ? me : week.holders.firstOrNull,
        mine: mine,
        due: null,
        ahead: null,
        place: chore.isActive ? ChorePlace.week : ChorePlace.putAway,
        over: false,
        times: choreTimesDone(current, me: me ?? ''),
        area: week,
      );
    }
    final turn = current.pendingAssignment;
    final status = turn?.status.toLowerCase();
    final done = status == 'completed';
    String? holder;
    DateTime? due;
    bool mine;
    if (turn != null && (done || status == 'skipped')) {
      holder = current.nextAssigneeUserId;
      // Doing a housemate's turn is doing one's own next one: theirs comes
      // in its place.
      if (done && turn.userId.isNotEmpty) {
        final by = switch (turn.completedBy) {
          final String id when id.isNotEmpty => id,
          _ => me,
        };
        if (by != turn.userId && holder == by) holder = turn.userId;
      }
      if (chore.assignmentConfig.length == 1) {
        holder ??= chore.assignmentConfig.single;
      }
      mine = holder != null && holder == me;
      due = done
          ? nextChoreDue((turn.completedAt ?? now).toLocal(), chore,
              turnDue: turn.dueDate)
          : turn.dueDate;
    } else {
      // Before the server made its first turn: who it will start with.
      holder = turn == null
          ? current.starting
              ? current.nextAssigneeUserId
              : null
          : turn.userId.isEmpty
              ? null
              : turn.userId;
      mine = current.assignedToMe || holder != null && holder == me;
      due = turn == null ? current.startsOn : turn.dueDate;
    }
    due ??= nextChoreDue(now, chore);
    final times = choreTimesDone(current, me: me ?? '');
    // Made here, and nobody known to start with: nobody's for a moment, which
    // is not the same as anyone's.
    final settling = turn == null &&
        current.starting &&
        chore.assignmentType != 'no-assignment';
    return ChoreTurn._(
      current: current,
      holder: holder,
      mine: mine,
      due: due,
      ahead: due == null ? null : daysBetween(now, due),
      place: placeOfTurn(
        chore: chore,
        due: due,
        held: holder != null || settling,
        mine: mine,
        now: now,
      ),
      over: chore.frequency == 'none' &&
          (done || turn == null && times.isNotEmpty),
      times: times,
    );
  }

  final CurrentChore current;

  /// Whose turn it is; null for nobody's, or not known yet.
  final String? holder;
  final bool mine;

  /// The day it is for; null for one with no day.
  final DateTime? due;

  /// Days until then, below zero once it has passed.
  final int? ahead;
  final ChorePlace place;

  /// Done, and it does not come back.
  final bool over;

  /// The times it was done that the app knows of, oldest first.
  final List<TimeDone> times;

  /// Its week, for an area of the cleaning plan; it has no day of its own.
  final AreaWeek? area;

  Chore get chore => current.chore;
  String get id => current.chore.id;
  String get name => current.chore.name;

  /// Its day has come.
  bool get isNow =>
      (ahead ?? 0) <= 0 &&
      place != ChorePlace.week &&
      place != ChorePlace.later &&
      place != ChorePlace.putAway;

  TimeDone? get last => times.lastOrNull;

  /// There is a turn the server can move or hand on.
  bool get canMove => current.pendingAssignment != null || current.starting;

  /// The server keeps who did what, takes "Ben did it" and answers.
  bool get knowsPlan => current.marks != null;

  /// What a row draws; anything else about the chore may change without it.
  Object get _drawn => (
        id,
        name,
        chore.category,
        chore.frequency,
        chore.periodInterval,
        holder,
        mine,
        due == null ? null : dateOnly(due!),
        ahead,
        place,
        over,
        current.pendingAssignment?.handedFrom,
        current.pendingAssignment?.handedReason,
        current.pendingAssignment?.awayEndsOn,
        chore.supplies.length,
        area,
      );

  @override
  bool operator ==(Object other) =>
      other is ChoreTurn &&
      other._drawn == _drawn &&
      listEquals(other.times, times) &&
      listEquals(other.current.subtasks, current.subtasks);

  @override
  int get hashCode => Object.hash(_drawn, Object.hashAll(times));
}

/// The turns that have waited a while for the reader or for anyone, what
/// waits longest first: enough of them, and the tab offers to start again.
List<ChoreTurn> waitedAWhile(Iterable<ChoreTurn> turns) => [
      for (final t in turns)
        if ((t.place == ChorePlace.yours || t.place == ChorePlace.anyone) &&
            t.canMove &&
            (t.ahead ?? 0) <= -3)
          t,
    ]..sort((a, b) => a.ahead!.compareTo(b.ahead!));

/// [current] with its open turn done by [by] now, as the app shows it until
/// the household's chores say so themselves.
CurrentChore doneNow(CurrentChore current,
    {required String? by, required DateTime now}) {
  final turn = current.pendingAssignment;
  return current.withTurn(ChoreAssignment(
    id: turn?.id ?? 'local-done',
    choreId: current.chore.id,
    userId: turn?.userId ?? '',
    dueDate: turn?.dueDate,
    assignedAt: turn?.assignedAt ?? now,
    status: 'completed',
    completedAt: now,
    completedBy: by,
    weekOn: turn?.weekOn,
    sharedWith: turn?.sharedWith ?? const [],
  ));
}
