import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

import '../models/chore_models.dart';
import '../models/cleaning_models.dart';
import 'chore_day.dart';

/// An area of the cleaning plan in the open week: who has it, whether it is
/// done, and what the week before left of it. It has no day and is never
/// late; the next week starts it afresh.
@immutable
class AreaWeek {
  const AreaWeek._({
    required this.id,
    required this.plan,
    required this.holders,
    required this.done,
    required this.open,
    required this.coversFor,
    required this.coversUntil,
    required this.undone,
    required this.left,
  });

  /// [current] in the open week of [plan], which is null where only the area
  /// is at hand (Home): then its own turn says which week that is.
  factory AreaWeek.of(CurrentChore current, CleaningPlan? plan,
      {required String? me}) {
    final pending = current.pendingAssignment;
    final last = current.lastAssignment;
    final turn = pending ??
        (last != null &&
                plan != null &&
                last.weekOn == plan.weekOn &&
                last.status.toLowerCase() == 'completed'
            ? last
            : null);
    final was = plan?.area(current.chore.id);
    final done = turn?.status.toLowerCase() == 'completed';
    final covers =
        turn?.handedReason == 'away' && !done ? turn!.handedFrom : null;
    return AreaWeek._(
      id: current.chore.id,
      plan: plan,
      holders: [...?turn?.holders],
      done: done
          ? TimeDone(
              by: switch (turn!.completedBy ?? turn.userId) {
                '' => me ?? '',
                final id => id,
              },
              on: dateOnly(turn.completedAt ?? turn.assignedAt),
              turnId: turn.id,
            )
          : null,
      open: current.turnOpen && turn!.holders.isNotEmpty,
      coversFor: covers,
      coversUntil: covers == null
          ? null
          : turn!.awayEndsOn ??
              plan?.away
                  .where((a) =>
                      a.userId == covers && a.startsOn.isBefore(plan.swapsOn))
                  .map((a) => a.endsOn)
                  .maxOrNull,
      undone: was?.undone ?? false,
      left: was?.left ?? const [],
    );
  }

  final String id;
  final CleaningPlan? plan;

  /// Who has it this week; nobody has one that came in halfway.
  final List<String> holders;

  /// When it was done this week and by whom.
  final TimeDone? done;

  /// Somebody has it and it is still to do.
  final bool open;

  /// Whose it would be, were they not away, and their last day away.
  final String? coversFor;
  final DateTime? coversUntil;

  /// Whoever had it last week did not get to it, or not to these parts.
  final bool undone;
  final List<String> left;

  /// Its part [id] was left from last week and is still to do.
  bool leftOver(ChoreSubtask part) => !part.completed && left.contains(part.id);

  @override
  bool operator ==(Object other) =>
      other is AreaWeek &&
      other.id == id &&
      other.plan == plan &&
      listEquals(other.holders, holders) &&
      other.done == done &&
      other.open == open &&
      other.coversFor == coversFor &&
      other.coversUntil == coversUntil;

  @override
  int get hashCode => Object.hash(
      id, Object.hashAll(holders), done, open, coversFor, coversUntil);
}
