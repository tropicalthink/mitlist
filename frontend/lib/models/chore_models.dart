import 'package:flutter/foundation.dart';

import '../utils/cleaning_plan.dart';

class Chore {
  final String id;
  final String groupId;
  final String name;
  final String? description;
  final String rotationType;
  final String frequency;
  final int periodInterval;
  final List<String> periodConfig;
  final DateTime? startDate;
  final bool trackDateOnly;
  final bool rollover;
  final String assignmentType;
  final List<String> assignmentConfig;
  final bool isActive;
  final List<String> supplies;
  final String? category;

  /// Whether [supplies] are all it has. An older server left them out of the
  /// household's chores: an edit must not take that for having none.
  final bool suppliesKnown;

  /// How big a job it is, 1 (quick) to 3 (big); null when nobody said (or
  /// from an older server), counted as 2.
  final int? effort;

  /// The cleaning plan it is an area of (plans/076), or the one it rests in
  /// while the plan says the same.
  final String? cleaningPlanId;
  final String? restsInPlan;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Chore({
    required this.id,
    required this.groupId,
    required this.name,
    this.description,
    required this.rotationType,
    required this.frequency,
    this.periodInterval = 1,
    this.periodConfig = const [],
    this.startDate,
    this.trackDateOnly = false,
    this.rollover = false,
    this.assignmentType = 'round-robin',
    this.assignmentConfig = const [],
    required this.isActive,
    this.supplies = const [],
    this.suppliesKnown = true,
    this.category,
    this.effort,
    this.cleaningPlanId,
    this.restsInPlan,
    required this.createdAt,
    required this.updatedAt,
  });

  factory Chore.fromJson(Map<String, dynamic> json) => Chore(
        id: json['id'] as String,
        groupId: json['group_id'] as String,
        name: json['name'] as String,
        description: json['description'] as String?,
        rotationType: json['rotation_type'] as String? ?? 'none',
        frequency: json['frequency'] as String? ?? 'daily',
        periodInterval: json['period_interval'] as int? ?? 1,
        periodConfig: (json['period_config'] as List<dynamic>? ?? const [])
            .map((v) => v as String)
            .toList(),
        startDate: json['start_date'] != null
            ? DateTime.parse(json['start_date'] as String)
            : null,
        trackDateOnly: json['track_date_only'] as bool? ?? false,
        rollover: json['rollover'] as bool? ?? false,
        assignmentType: json['assignment_type'] as String? ?? 'round-robin',
        assignmentConfig:
            (json['assignment_config'] as List<dynamic>? ?? const [])
                .map((v) => v as String)
                .toList(),
        isActive: json['is_active'] as bool? ?? true,
        supplies: (json['supplies'] as List<dynamic>? ?? const [])
            .map((v) => v as String)
            .toList(),
        suppliesKnown: json['supplies'] != null,
        category: json['category'] as String?,
        effort: (json['effort'] as num?)?.toInt(),
        cleaningPlanId: json['cleaning_plan_id'] as String?,
        restsInPlan: json['rests_in_plan'] as String?,
        createdAt: DateTime.parse(json['created_at'] as String),
        updatedAt: DateTime.parse(json['updated_at'] as String),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'group_id': groupId,
        'name': name,
        if (description != null) 'description': description,
        'rotation_type': rotationType,
        'frequency': frequency,
        'period_interval': periodInterval,
        'period_config': periodConfig,
        if (startDate != null)
          'start_date': startDate!.toUtc().toIso8601String(),
        'track_date_only': trackDateOnly,
        'rollover': rollover,
        'assignment_type': assignmentType,
        'assignment_config': assignmentConfig,
        'is_active': isActive,
        if (suppliesKnown) 'supplies': supplies,
        if (category != null) 'category': category,
        if (effort != null) 'effort': effort,
        if (cleaningPlanId != null) 'cleaning_plan_id': cleaningPlanId,
        if (restsInPlan != null) 'rests_in_plan': restsInPlan,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };
}

class CreateChoreRequest {
  final String groupId;
  final String name;
  final String? description;
  final String rotationType;
  final String frequency;
  final int periodInterval;
  final List<String> periodConfig;
  final DateTime? startDate;
  final bool trackDateOnly;
  final bool rollover;
  final String assignmentType;
  final List<String> assignmentConfig;
  final bool isActive;
  final List<String> supplies;
  final String? category;

  /// 1 to 3; an older server refuses the field, so the service sends the
  /// request again without it (see [ChoreService.createChore]).
  final int? effort;
  const CreateChoreRequest({
    required this.groupId,
    required this.name,
    this.description,
    this.rotationType = 'none',
    this.frequency = 'daily',
    this.periodInterval = 1,
    this.periodConfig = const [],
    this.startDate,
    this.trackDateOnly = false,
    this.rollover = false,
    this.assignmentType = 'round-robin',
    this.assignmentConfig = const [],
    this.isActive = true,
    this.supplies = const [],
    this.category,
    this.effort,
  });
  Map<String, dynamic> toJson() => {
        'group_id': groupId,
        'name': name,
        if (description != null) 'description': description,
        'rotation_type': rotationType,
        'frequency': frequency,
        'period_interval': periodInterval,
        'period_config': periodConfig,
        if (startDate != null)
          'start_date': startDate!.toUtc().toIso8601String(),
        'track_date_only': trackDateOnly,
        'rollover': rollover,
        'assignment_type': assignmentType,
        'assignment_config': assignmentConfig,
        'is_active': isActive,
        'supplies': supplies,
        if (category != null) 'category': category,
        if (effort != null) 'effort': effort,
      };

  /// Inverse of [toJson], so a queued offline create can be rebuilt from its
  /// durable outbox payload when it finally drains.
  factory CreateChoreRequest.fromJson(Map<String, dynamic> json) =>
      CreateChoreRequest(
        groupId: json['group_id'] as String,
        name: json['name'] as String,
        description: json['description'] as String?,
        rotationType: json['rotation_type'] as String? ?? 'none',
        frequency: json['frequency'] as String? ?? 'daily',
        periodInterval: (json['period_interval'] as num?)?.toInt() ?? 1,
        periodConfig: _stringList(json['period_config']),
        startDate: json['start_date'] == null
            ? null
            : DateTime.parse(json['start_date'] as String),
        trackDateOnly: json['track_date_only'] as bool? ?? false,
        rollover: json['rollover'] as bool? ?? false,
        assignmentType: json['assignment_type'] as String? ?? 'round-robin',
        assignmentConfig: _stringList(json['assignment_config']),
        isActive: json['is_active'] as bool? ?? true,
        supplies: _stringList(json['supplies']),
        category: json['category'] as String?,
        effort: (json['effort'] as num?)?.toInt(),
      );

  static List<String> _stringList(Object? raw) =>
      raw is List ? raw.whereType<String>().toList() : const [];
}

class UpdateChoreRequest {
  final String? name;
  final String? description;
  final String? rotationType;
  final String? frequency;
  final int? periodInterval;
  final List<String>? periodConfig;
  final DateTime? startDate;
  final bool? trackDateOnly;
  final bool? rollover;
  final String? assignmentType;
  final List<String>? assignmentConfig;
  final bool? isActive;
  final List<String>? supplies;
  final String? category;
  final int? effort;

  const UpdateChoreRequest({
    this.name,
    this.description,
    this.rotationType,
    this.frequency,
    this.periodInterval,
    this.periodConfig,
    this.startDate,
    this.trackDateOnly,
    this.rollover,
    this.assignmentType,
    this.assignmentConfig,
    this.isActive,
    this.supplies,
    this.category,
    this.effort,
  });

  Map<String, dynamic> toJson() {
    final m = <String, dynamic>{};
    if (name != null) m['name'] = name;
    if (description != null) m['description'] = description;
    if (rotationType != null) m['rotation_type'] = rotationType;
    if (frequency != null) m['frequency'] = frequency;
    if (periodInterval != null) m['period_interval'] = periodInterval;
    if (periodConfig != null) m['period_config'] = periodConfig;
    if (startDate != null) {
      m['start_date'] = startDate!.toUtc().toIso8601String();
    }
    if (trackDateOnly != null) m['track_date_only'] = trackDateOnly;
    if (rollover != null) m['rollover'] = rollover;
    if (assignmentType != null) m['assignment_type'] = assignmentType;
    if (assignmentConfig != null) m['assignment_config'] = assignmentConfig;
    if (isActive != null) m['is_active'] = isActive;
    if (supplies != null) m['supplies'] = supplies;
    if (category != null) m['category'] = category;
    if (effort != null) m['effort'] = effort;
    return m;
  }
}

class CompleteChoreRequest {
  final String? notes;
  const CompleteChoreRequest({this.notes});
  Map<String, dynamic> toJson() => {
        if (notes != null) 'notes': notes,
      };
}

class RescheduleChoreRequest {
  final DateTime? dueDate;
  final String? assigneeId;

  const RescheduleChoreRequest({this.dueDate, this.assigneeId});

  Map<String, dynamic> toJson() => {
        if (dueDate != null) 'due_date': dueDate!.toUtc().toIso8601String(),
        if (assigneeId != null) 'assignee_id': assigneeId,
      };
}

class ChoreAssignment {
  final String id;
  final String choreId;
  final String userId;
  final String status;
  final DateTime? dueDate;
  final DateTime assignedAt;
  final DateTime? completedAt;
  final String? skipReason;

  /// Who did a completed turn: the assignee or a housemate who covered.
  /// Null from an older server; empty on a turn this device just completed
  /// (that was the reader).
  final String? completedBy;

  /// Who the turn was passed on from and why (`away`, `leaving`; `given` by
  /// a housemate, or `taken` by whoever holds it now), and the last day of
  /// that time away while it is not over (plan 072, thread 6). Null from a
  /// server that does not send them.
  final String? handedFrom;
  final String? handedReason;
  final DateTime? awayEndsOn;

  /// Of an area of the cleaning plan (plans/076): the day its week began, and
  /// who has it beside [userId].
  final DateTime? weekOn;
  final List<String> sharedWith;

  /// Whose turn it is: one person's, or several who share an area.
  List<String> get holders => [if (userId.isNotEmpty) userId, ...sharedWith];

  /// Passed on to its holder because [handedFrom] is away now.
  bool get handedForAway =>
      handedFrom != null && handedReason == 'away' && awayEndsOn != null;

  const ChoreAssignment({
    required this.id,
    required this.choreId,
    required this.userId,
    required this.status,
    required this.dueDate,
    required this.assignedAt,
    required this.completedAt,
    this.skipReason,
    this.completedBy,
    this.handedFrom,
    this.handedReason,
    this.awayEndsOn,
    this.weekOn,
    this.sharedWith = const [],
  });

  factory ChoreAssignment.fromJson(Map<String, dynamic> json) =>
      ChoreAssignment(
        id: json['id'] as String,
        choreId: json['chore_id'] as String,
        userId: json['user_id'] as String,
        status: json['status'] as String? ?? 'pending',
        // The server sends instants in UTC (a due day is the household's
        // midnight); screens read the day, so keep them in local time.
        dueDate: json['due_date'] != null
            ? DateTime.parse(json['due_date'] as String).toLocal()
            : null,
        assignedAt: DateTime.parse(json['assigned_at'] as String).toLocal(),
        completedAt: json['completed_at'] != null
            ? DateTime.parse(json['completed_at'] as String).toLocal()
            : null,
        skipReason: json['skip_reason'] as String?,
        completedBy: json['completed_by'] as String?,
        handedFrom: json['handed_from'] as String?,
        handedReason: json['handed_reason'] as String?,
        // A household date: kept as that day, not an instant.
        awayEndsOn: switch (json['away_ends_on']) {
          final String day => DateTime.tryParse(day),
          _ => null,
        },
        weekOn: DateTime.tryParse('${json['week_on']}'),
        sharedWith: [...?(json['shared_with'] as List?)?.whereType<String>()],
      );

  /// Its week and who shares it, as the server sends them.
  Map<String, dynamic> areaJson() => {
        if (weekOn case final day?) 'week_on': cleaningDate(day),
        if (sharedWith.isNotEmpty) 'shared_with': sharedWith,
      };

  /// The handoff's fields as the server sends them, for the device's copy.
  Map<String, dynamic> handoffJson() => {
        if (handedFrom != null) 'handed_from': handedFrom,
        if (handedReason != null) 'handed_reason': handedReason,
        if (awayEndsOn case final day?) 'away_ends_on': cleaningDate(day),
      };
}

/// One quiet offer to change a chore's plan, from what the household does
/// (the server's `choreschedule.Offer`): `rhythm` (every [everyDays] days),
/// `weekday` ([weekday]), `mine` (the reader does it every time) or
/// `put_away` (nobody has in [quietDays] days). [times] is how often it was
/// done that way.
class ChoreOffer {
  final String kind;
  final int everyDays;
  final String weekday;
  final int times;
  final int quietDays;

  const ChoreOffer({
    required this.kind,
    this.everyDays = 0,
    this.weekday = '',
    this.times = 0,
    this.quietDays = 0,
  });

  factory ChoreOffer.fromJson(Map<String, dynamic> json) => ChoreOffer(
        kind: json['kind'] as String? ?? '',
        everyDays: (json['every_days'] as num?)?.toInt() ?? 0,
        weekday: json['weekday'] as String? ?? '',
        times: (json['times'] as num?)?.toInt() ?? 0,
        quietDays: (json['quiet_days'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'kind': kind,
        if (everyDays > 0) 'every_days': everyDays,
        if (weekday.isNotEmpty) 'weekday': weekday,
        if (times > 0) 'times': times,
        if (quietDays > 0) 'quiet_days': quietDays,
      };

  /// What a yes changes, as the server does it (`choreschedule.AnsweredRule`).
  UpdateChoreRequest answered(Chore chore, {required String me}) {
    UpdateChoreRequest plan({
      String? frequency,
      int? interval,
      List<String>? days,
      List<String>? people,
      bool? active,
    }) =>
        UpdateChoreRequest(
          frequency: frequency,
          periodInterval: interval,
          periodConfig: days,
          assignmentType: people == null ? null : 'round-robin',
          assignmentConfig: people,
          isActive: active,
          // Left out, these two are cleared.
          description: chore.description ?? '',
          category: chore.category ?? '',
        );
    final day = chore.frequency == 'weekly' && chore.periodConfig.length == 1
        ? chore.periodConfig
        : const <String>[];
    return switch (kind) {
      'put_away' => plan(active: false),
      'mine' => plan(people: [me]),
      'weekday' => plan(days: [weekday]),
      _ when everyDays % 7 == 0 =>
        plan(frequency: 'weekly', interval: everyDays ~/ 7, days: day),
      _ when everyDays == 30 =>
        plan(frequency: 'monthly', interval: 1, days: const []),
      _ => plan(frequency: 'daily', interval: everyDays, days: const []),
    };
  }
}

class CurrentChore {
  final Chore chore;
  final ChoreAssignment? pendingAssignment;
  final ChoreAssignment? lastAssignment;
  final String dueStatus;
  final bool assignedToMe;

  /// Who the turn passes to after the pending assignment; only set when the
  /// rotation is deterministic (sequential assignment types). For a chore
  /// made here and not sent yet, who the server will start with.
  final String? nextAssigneeUserId;

  /// Made here, and the server's first turn has not been read yet: it is
  /// [nextAssigneeUserId]'s, from [startsOn] where that is not the day its
  /// plan says (both on this device only).
  final bool starting;
  final DateTime? startsOn;

  /// The times it was done in the last five weeks, oldest first: by whom, on
  /// which day. Null from a server that does not tell them; one that does
  /// also takes "Ben did it" and answers to its [offer]s.
  final List<TimeDone>? marks;

  /// The one change to the household's plan worth offering the reader now.
  final ChoreOffer? offer;

  /// Its subtasks in order, ticked for the turn that is open; null while
  /// they are not known (an older server tells them one chore at a time).
  final List<ChoreSubtask>? subtasks;

  /// The household's read brings the subtasks: every phone sees a tick as it
  /// is made, who made it, and a new turn starts with them all to do.
  final bool sharesSubtasks;

  /// The household's cleaning plan as the server tells it, beside the first of
  /// its areas alone ([putCleaningPlan]): it comes with the chores and is kept
  /// with them. Read it with `cleaningPlanOf`.
  final Map<String, dynamic>? cleaningPlanJson;

  /// An area of the cleaning plan, not a chore of its own.
  bool get isArea => chore.cleaningPlanId != null;

  /// How many of its subtasks are ticked.
  int get ticked => subtasks?.where((s) => s.completed).length ?? 0;

  /// The current turn is still to do: not done, and not skipped (a skip
  /// queued offline marks the cached turn before the server passes it on).
  bool get turnOpen {
    final status = pendingAssignment?.status.toLowerCase();
    return pendingAssignment != null &&
        status != 'completed' &&
        status != 'skipped';
  }

  /// The finished turn the server told of last, whoever did or skipped it;
  /// null while a newer one finished here is not in that yet.
  String? get lastTurnId =>
      pendingAssignment == null || turnOpen ? lastAssignment?.id : null;

  /// The same chore with [turn] as the one it is on.
  CurrentChore withTurn(ChoreAssignment turn) => _with(turn: turn);

  /// The same chore with its open turn handed to [to], as the server does it
  /// (`ChoreRepository._handTurn` writes the same down).
  CurrentChore handedTo(String to, {required String? me}) {
    final turn = pendingAssignment;
    if (turn == null) return _with(next: to, toMe: to == me);
    if (turn.userId == to) return this;
    final from = turn.userId.isEmpty ? null : turn.userId;
    // Handed back, it is simply theirs again.
    final back = turn.handedFrom == to;
    return _with(
      turn: ChoreAssignment(
        id: turn.id,
        choreId: turn.choreId,
        userId: to,
        status: turn.status,
        dueDate: turn.dueDate,
        assignedAt: turn.assignedAt,
        completedAt: turn.completedAt,
        handedFrom: from == null
            ? turn.handedFrom
            : back
                ? null
                : from,
        handedReason: from == null
            ? turn.handedReason
            : back
                ? null
                : to == me
                    ? 'taken'
                    : 'given',
      ),
      next: from != null && nextAssigneeUserId == to ? from : null,
      toMe: to == me,
    );
  }

  /// The same area of the cleaning plan with [holders] for the week, as the
  /// server has them once two people changed places.
  CurrentChore heldBy(List<String> holders, {required String? me}) {
    final turn = pendingAssignment;
    if (turn == null || holders.isEmpty) return this;
    return _with(
      turn: ChoreAssignment(
        id: turn.id,
        choreId: turn.choreId,
        userId: holders.first,
        sharedWith: holders.sublist(1),
        status: turn.status,
        dueDate: turn.dueDate,
        assignedAt: turn.assignedAt,
        completedAt: turn.completedAt,
        weekOn: turn.weekOn,
        handedFrom: turn.userId,
        handedReason: holders.contains(me) ? 'taken' : 'given',
      ),
      toMe: holders.contains(me),
    );
  }

  /// The same chore with [subtasks].
  CurrentChore withSubtasks(List<ChoreSubtask> subtasks) =>
      _with(subtasks: subtasks);

  CurrentChore _with({
    ChoreAssignment? turn,
    List<ChoreSubtask>? subtasks,
    String? next,
    bool? toMe,
  }) =>
      CurrentChore(
        chore: chore,
        pendingAssignment: turn ?? pendingAssignment,
        lastAssignment: lastAssignment,
        dueStatus: dueStatus,
        assignedToMe: toMe ?? assignedToMe,
        nextAssigneeUserId: next ?? nextAssigneeUserId,
        starting: starting,
        startsOn: startsOn,
        marks: marks,
        offer: offer,
        subtasks: subtasks ?? this.subtasks,
        sharesSubtasks: sharesSubtasks,
        cleaningPlanJson: cleaningPlanJson,
      );

  const CurrentChore({
    required this.chore,
    this.pendingAssignment,
    this.lastAssignment,
    required this.dueStatus,
    required this.assignedToMe,
    this.nextAssigneeUserId,
    this.starting = false,
    this.startsOn,
    this.marks,
    this.offer,
    this.subtasks,
    this.sharesSubtasks = false,
    this.cleaningPlanJson,
  });

  factory CurrentChore.fromJson(Map<String, dynamic> json) => CurrentChore(
        chore: Chore.fromJson((json['chore'] as Map).cast<String, dynamic>()),
        pendingAssignment: json['pending_assignment'] != null
            ? ChoreAssignment.fromJson(
                (json['pending_assignment'] as Map).cast<String, dynamic>(),
              )
            : null,
        lastAssignment: json['last_assignment'] != null
            ? ChoreAssignment.fromJson(
                (json['last_assignment'] as Map).cast<String, dynamic>(),
              )
            : null,
        dueStatus: json['due_status'] as String? ?? 'unscheduled',
        assignedToMe: json['assigned_to_me'] as bool? ?? false,
        nextAssigneeUserId: json['next_assignee_user_id'] as String?,
        starting: json['pending_assignment'] == null &&
            (json['starting'] == true ||
                ((json['chore'] as Map)['id'] as String).startsWith('local-')),
        startsOn: DateTime.tryParse(json['starts_on'] as String? ?? ''),
        marks: switch (json['marks']) {
          final List<dynamic> marks => [
              for (final m in marks.whereType<Map>())
                if (TimeDone.read(m) case final done?) done,
            ],
          _ => null,
        },
        offer: switch (json['offer']) {
          final Map<dynamic, dynamic> offer =>
            ChoreOffer.fromJson(offer.cast<String, dynamic>()),
          _ => null,
        },
        subtasks: switch (json['subtasks']) {
          final List<dynamic> all => [
              for (final (i, s) in all.whereType<Map>().indexed)
                ChoreSubtask.fromJson({
                  'chore_id': (json['chore'] as Map)['id'],
                  'position': i,
                  ...s.cast<String, dynamic>(),
                }),
            ]..sort((a, b) => a.position.compareTo(b.position)),
          _ => null,
        },
        sharesSubtasks:
            json['subtasks'] is List && json['own_subtasks'] != true,
        cleaningPlanJson: switch (json['cleaning_plan']) {
          final Map<dynamic, dynamic> plan => plan.cast<String, dynamic>(),
          _ => null,
        },
      );
}

/// Keeps [plan] with the raw [entries] of a household's chores, beside the
/// first of its areas; null for none.
void putCleaningPlan(List<dynamic> entries, Map<dynamic, dynamic>? plan) {
  for (final e in entries) {
    if (e is Map) e.remove('cleaning_plan');
  }
  for (final area in plan?['areas'] as List? ?? const []) {
    for (final e in entries) {
      if (area is Map && e is Map && (e['chore'] as Map)['id'] == area['id']) {
        e['cleaning_plan'] = plan;
        return;
      }
    }
  }
}

/// One time a chore was done: by whom, on which day.
@immutable
class TimeDone {
  const TimeDone({
    required this.by,
    required this.on,
    this.turnId,
    this.turnOf,
    this.thanks = const [],
  });

  static TimeDone? read(Map<dynamic, dynamic> json) =>
      switch ((json['by'], DateTime.tryParse('${json['on']}'))) {
        (final String by, final DateTime on) => TimeDone(
            by: by,
            on: on,
            turnId: json['id'] as String?,
            turnOf: json['for'] as String?,
            thanks: [...?(json['thanks'] as List?)?.whereType<String>()],
          ),
        _ => null,
      };

  final String by;
  final DateTime on;

  /// The turn that was done; null from a server that does not name it.
  final String? turnId;

  /// Whose turn it was, when somebody else did it.
  final String? turnOf;

  /// Who said thanks for it.
  final List<String> thanks;

  Map<String, dynamic> toJson() => {
        'by': by,
        'on': on.toIso8601String().substring(0, 10),
        if (turnId != null) 'id': turnId,
        if (turnOf != null) 'for': turnOf,
        if (thanks.isNotEmpty) 'thanks': thanks,
      };

  @override
  bool operator ==(Object other) =>
      other is TimeDone &&
      other.by == by &&
      other.on == on &&
      other.turnId == turnId &&
      other.turnOf == turnOf &&
      listEquals(other.thanks, thanks);

  @override
  int get hashCode =>
      Object.hash(by, on, turnId, turnOf, Object.hashAll(thanks));
}

class ChoreStats {
  final int trackedCount;
  final DateTime? lastTrackedAt;
  final String? lastDoneByUserId;
  final double? averageFrequencyHours;

  const ChoreStats({
    required this.trackedCount,
    this.lastTrackedAt,
    this.lastDoneByUserId,
    this.averageFrequencyHours,
  });

  factory ChoreStats.fromJson(Map<String, dynamic> json) => ChoreStats(
        trackedCount: json['tracked_count'] as int? ?? 0,
        lastTrackedAt: json['last_tracked_at'] != null
            ? DateTime.parse(json['last_tracked_at'] as String).toLocal()
            : null,
        lastDoneByUserId: json['last_done_by_user_id'] as String?,
        averageFrequencyHours:
            (json['average_frequency_hours'] as num?)?.toDouble(),
      );
}

class ChoreDetails {
  final Chore chore;
  final ChoreAssignment? pendingAssignment;
  final ChoreAssignment? lastAssignment;
  final ChoreStats stats;
  final String dueStatus;
  final bool assignedToMe;

  /// Who the turn passes to after the pending assignment; only set when the
  /// rotation is deterministic (sequential assignment types).
  final String? nextAssigneeUserId;

  const ChoreDetails({
    required this.chore,
    this.pendingAssignment,
    this.lastAssignment,
    required this.stats,
    required this.dueStatus,
    required this.assignedToMe,
    this.nextAssigneeUserId,
  });

  factory ChoreDetails.fromJson(Map<String, dynamic> json) => ChoreDetails(
        chore: Chore.fromJson((json['chore'] as Map).cast<String, dynamic>()),
        pendingAssignment: json['pending_assignment'] != null
            ? ChoreAssignment.fromJson(
                (json['pending_assignment'] as Map).cast<String, dynamic>(),
              )
            : null,
        lastAssignment: json['last_assignment'] != null
            ? ChoreAssignment.fromJson(
                (json['last_assignment'] as Map).cast<String, dynamic>(),
              )
            : null,
        stats:
            ChoreStats.fromJson((json['stats'] as Map).cast<String, dynamic>()),
        dueStatus: json['due_status'] as String? ?? 'unscheduled',
        assignedToMe: json['assigned_to_me'] as bool? ?? false,
        nextAssigneeUserId: json['next_assignee_user_id'] as String?,
      );
}

/// A member away from home from [startsOn] to [endsOn], both included (the
/// household's dates). Their chore turns pass to housemates meanwhile.
class MemberAway {
  final String userId;
  final DateTime startsOn;
  final DateTime endsOn;

  /// On the reader's own time away that has ended: how many turns were
  /// passed on from them during it (plan 072, thread 6). 0 otherwise.
  final int handed;

  const MemberAway({
    required this.userId,
    required this.startsOn,
    required this.endsOn,
    this.handed = 0,
  });

  factory MemberAway.fromJson(Map<String, dynamic> json) => MemberAway(
        userId: json['user_id'] as String,
        startsOn: DateTime.parse(json['starts_on'] as String),
        endsOn: DateTime.parse(json['ends_on'] as String),
        handed: (json['handed'] as num?)?.toInt() ?? 0,
      );

  /// Away on [day] (a local date).
  bool covers(DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    return !d.isBefore(startsOn) && !d.isAfter(endsOn);
  }
}

class SkipChoreRequest {
  final String? skipReason;
  const SkipChoreRequest({this.skipReason});
  Map<String, dynamic> toJson() => {
        if (skipReason != null) 'skip_reason': skipReason,
      };
}

class ChoreSubtask {
  final String id;
  final String choreId;
  final String title;
  final bool completed;
  final int position;

  /// Who ticked it for the turn that is open and when, while it is ticked;
  /// null from an older server.
  final String? tickedBy;
  final DateTime? tickedAt;

  const ChoreSubtask({
    required this.id,
    required this.choreId,
    required this.title,
    this.completed = false,
    this.position = 0,
    this.tickedBy,
    this.tickedAt,
  });

  factory ChoreSubtask.fromJson(Map<String, dynamic> json) => ChoreSubtask(
        id: json['id'] as String,
        choreId: json['chore_id'] as String,
        title: json['title'] as String,
        completed: json['completed'] as bool? ?? false,
        position: json['position'] as int? ?? 0,
        tickedBy: json['ticked_by'] as String?,
        tickedAt: switch (json['ticked_at']) {
          final String at => DateTime.tryParse(at)?.toLocal(),
          _ => null,
        },
      );

  /// As the device keeps it beside its chore.
  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'position': position,
        if (completed) 'completed': true,
        if (completed && tickedBy != null) 'ticked_by': tickedBy,
        if (completed && tickedAt != null)
          'ticked_at': tickedAt!.toUtc().toIso8601String(),
      };

  @override
  bool operator ==(Object other) =>
      other is ChoreSubtask &&
      other.id == id &&
      other.title == title &&
      other.completed == completed &&
      other.position == position &&
      other.tickedBy == tickedBy &&
      other.tickedAt == tickedAt;

  @override
  int get hashCode =>
      Object.hash(id, title, completed, position, tickedBy, tickedAt);
}

class CreateSubtaskRequest {
  final String title;
  const CreateSubtaskRequest({required this.title});
  Map<String, dynamic> toJson() => {'title': title};
}

class UpdateSubtaskRequest {
  final String? title;
  final bool? completed;
  final int? position;
  const UpdateSubtaskRequest({this.title, this.completed, this.position});
  Map<String, dynamic> toJson() {
    final m = <String, dynamic>{};
    if (title != null) m['title'] = title;
    if (completed != null) m['completed'] = completed;
    if (position != null) m['position'] = position;
    return m;
  }
}
