import 'dart:convert';

import '../models/chore_models.dart';
import '../models/cleaning_models.dart';
import 'calendar_days.dart';
import 'cleaning_plan.dart';

// What the cleaning plan (plans/076) does to a household's chores as this
// device keeps them (the raw entries of `ChoreRepository`): the week that ends
// while the phone is offline, and changes that are still on their way. The
// server does the same for good (repositories/cleaning_repo.go).

const _planKey = 'cleaning_plan';

/// The plan kept with [entries].
CleaningPlan? cleaningPlanIn(List<dynamic> entries) {
  for (final e in entries) {
    if (e is! Map) continue;
    if (e[_planKey] case final Map plan) {
      return CleaningPlan.fromJson(plan.cast<String, dynamic>());
    }
  }
  return null;
}

/// Keeps [plan] with [entries], beside the first of its areas; null for none.
void putCleaningPlan(List<dynamic> entries, Map<dynamic, dynamic>? plan) {
  for (final e in entries) {
    if (e is Map) e.remove(_planKey);
  }
  for (final area in plan?['areas'] as List? ?? const []) {
    final entry = area is Map ? _entry(entries, area['id']) : null;
    if (entry == null) continue;
    entry[_planKey] = plan;
    return;
  }
}

Map<dynamic, dynamic>? _entry(List<dynamic> entries, Object? chore) {
  for (final e in entries) {
    if (e is Map && e['chore'] is Map && (e['chore'] as Map)['id'] == chore) {
      return e;
    }
  }
  return null;
}

/// Lays a change of the plan that is still on its way, an outbox op of [type],
/// over [entries]. False when there was nothing to do.
bool applyCleaningOp(List<dynamic> entries, String type,
    Map<String, dynamic> payload, DateTime now) {
  final plan = payload['planId'];
  return switch ((type, payload['swap'])) {
    ('saveCleaningPlan', _) => saveCleaningEntries(entries, payload, now),
    ('stopCleaningPlan', _) => stopCleaningEntries(entries, plan, now),
    (_, final Map swap) => swapCleaningEntries(entries, plan, swap,
        undo: type == 'undoCleaningSwap'),
    _ => false,
  };
}

/// Opens the week that has begun by [now] where the kept one is over: last
/// week is never shown as this one. False when there was nothing to do.
bool turnCleaningOver(List<dynamic> entries, DateTime now) {
  final plan = cleaningPlanIn(entries);
  if (plan == null) return false;
  final (:weeks, on: _) =
      cleaningPassed(plan.swapsOn, plan.today(now), plan.everyWeeks);
  if (weeks == 0) return false;
  final week = plan.week(weeks);
  final next = plan.copyWith(
    weekOn: week.on,
    swapsOn: week.until,
    nextNo: plan.nextNo + weeks,
    swaps: [
      for (final s in plan.swaps)
        if (!s.weekOn.isBefore(week.on)) s,
    ],
    areas: [
      for (final area in plan.areas)
        _ended(area, _entry(entries, area.id), justNow: weeks == 1),
    ],
  );
  for (final area in next.areas) {
    final entry = _entry(entries, area.id);
    if (entry == null) continue;
    _give(entry, next, week.holders[area.id] ?? const [],
        covering: week.covering[area.id], now: now);
  }
  putCleaningPlan(entries, next.toJson());
  return true;
}

/// [area] in the week after the one [entry] holds, which ends: what was left
/// of it is told once, in the week that follows it.
CleaningArea _ended(CleaningArea area, Map<dynamic, dynamic>? entry,
    {required bool justNow}) {
  final turn = entry?['pending_assignment'];
  final left = <String>[];
  var undone = false;
  if (turn is Map) {
    undone = justNow && turn['status'] == 'pending';
    for (final part in (entry!['subtasks'] as List? ?? const [])) {
      if (part is! Map) continue;
      if (undone && part['completed'] != true) left.add('${part['id']}');
      part
        ..remove('completed')
        ..remove('ticked_by')
        ..remove('ticked_at');
    }
    entry['last_assignment'] = <String, dynamic>{
      ...turn.cast<String, dynamic>(),
      if (turn['status'] == 'pending') 'status': 'skipped',
    };
  }
  return CleaningArea(id: area.id, undone: undone, left: left);
}

/// The open week's turn of an area goes to [holders].
void _give(Map<dynamic, dynamic> entry, CleaningPlan plan, List<String> holders,
    {String? covering, required DateTime now}) {
  final id = (entry['chore'] as Map)['id'] as String;
  entry
    ..['pending_assignment'] = holders.isEmpty
        ? null
        : <String, dynamic>{
            'id': cleaningTurnId(id, plan.weekOn),
            'chore_id': id,
            'user_id': holders.first,
            if (holders.length > 1) 'shared_with': holders.sublist(1),
            'status': 'pending',
            'week_on': cleaningDate(plan.weekOn),
            'due_date': _lastDay(plan),
            'assigned_at': now.toUtc().toIso8601String(),
            'completed_at': null,
            if (covering != null) 'handed_from': covering,
            if (covering != null) 'handed_reason': 'away',
          }
    ..['due_status'] = 'later'
    ..['assigned_to_me'] = false
    ..['next_assignee_user_id'] = null;
}

/// The day an area is due, as an instant: the last of its week.
String _lastDay(CleaningPlan plan) => (plan.swapsAt ?? plan.swapsOn)
    .toUtc()
    .add(const Duration(days: -1))
    .toIso8601String();

/// What a stopped plan needs to be there again before the server says so.
Map<String, dynamic>? keptOfCleaning(List<dynamic> entries) {
  final plan = cleaningPlanIn(entries);
  if (plan == null) return null;
  return {
    'plan': plan.toJson(),
    'kept': [
      for (final area in plan.areas)
        if (_entry(entries, area.id) case final entry?) entry,
    ],
    'rests': [
      for (final e in entries)
        if (e is Map && e['chore'] is Map)
          if ((e['chore'] as Map)['rests_in_plan'] == plan.id)
            (e['chore'] as Map)['id'],
    ],
  };
}

/// Makes the plan, changes it, or starts it again, as the request in
/// [payload] says it. What the server would work out from what it knows of
/// the household comes beside it, in `show`.
bool saveCleaningEntries(
    List<dynamic> entries, Map<String, dynamic> payload, DateTime now) {
  final id = payload['planId'], request = payload['request'];
  if (id is! String || request is! Map) return false;
  final show = payload['show'] as Map? ?? const {};
  final kept = [...?(show['kept'] as List?)?.whereType<Map>()];
  var plan = cleaningPlanIn(entries);
  if (plan != null && plan.id != id) return false;
  final made = plan == null;
  final asked = [...?(request['areas'] as List?)?.whereType<Map>()];
  if (plan == null && asked.isEmpty) {
    final was = show['plan'];
    if (was is! Map) return false;
    for (final e in kept) {
      if (_entry(entries, (e['chore'] as Map)['id']) == null) {
        entries.add(_copy(e));
      }
    }
    putCleaningPlan(entries, was);
    _rest(entries, show['rests'], id);
    turnCleaningOver(entries, now);
    return true;
  }
  plan ??= CleaningPlan(
    id: id,
    groupId: payload['groupId'] as String,
    people: const [],
    weekOn: DateTime.parse(request['week_on'] as String),
    swapsOn: DateTime.parse(request['swaps_on'] as String),
    swapsAt: DateTime.tryParse('${show['swaps_at']}'),
    areas: const [],
    away: [
      for (final a in (show['away'] as List? ?? const []).whereType<Map>())
        MemberAway.fromJson(a.cast<String, dynamic>()),
    ],
  );
  var swapsOn = DateTime.tryParse('${request['swaps_on']}');
  while (!made && swapsOn != null && !swapsOn.isAfter(plan.today(now))) {
    swapsOn = addDays(swapsOn, 7);
  }
  plan = plan.copyWith(
    everyWeeks: (request['every_weeks'] as num?)?.toInt(),
    share: request['share'] as bool?,
    everyone: request['everyone'] as bool?,
    people: (request['people'] as List?)?.whereType<String>().toList(),
    nextNo: (request['next_no'] as num?)?.toInt(),
    swapsOn: swapsOn,
  );

  final removed = {...?(request['removed_areas'] as List?)};
  final parts = {...?(request['removed_parts'] as List?)};
  final areas = {for (final (i, a) in plan.areas.indexed) a.id: (at: i, a: a)};
  for (final a in asked) {
    final area = a['id'] as String;
    var entry = _entry(entries, area);
    if (entry == null) {
      final before =
          kept.where((e) => (e['chore'] as Map)['id'] == area).firstOrNull;
      entry = before == null ? _newArea(plan, area, now) : _copy(before);
      entries.add(entry);
    }
    (entry['chore'] as Map)
      ..['name'] = a['name']
      ..['category'] = a['category'];
    areas[area] = (
      at: (a['position'] as num?)?.toInt() ?? areas.length,
      a: areas[area]?.a ?? CleaningArea(id: area)
    );
    for (final p in (a['parts'] as List? ?? const []).whereType<Map>()) {
      final has = entry['subtasks'] as List;
      final part =
          has.whereType<Map>().where((s) => s['id'] == p['id']).firstOrNull;
      if (part == null) {
        has.add(<String, dynamic>{...p.cast<String, dynamic>()});
      } else {
        part.addAll(p);
      }
    }
  }
  entries.removeWhere((e) =>
      e is Map &&
      e['chore'] is Map &&
      removed.contains((e['chore'] as Map)['id']));
  removed.forEach(areas.remove);
  final order = areas.values.toList()..sort((a, b) => a.at.compareTo(b.at));
  plan = plan.copyWith(areas: [for (final o in order) o.a]);
  for (final area in plan.areas) {
    final entry = _entry(entries, area.id);
    if (entry == null) continue;
    (entry['chore'] as Map)['period_interval'] = plan.everyWeeks;
    if (entry['pending_assignment'] case final Map turn) {
      turn['due_date'] = _lastDay(plan);
    }
    if (entry['subtasks'] case final List<dynamic> has) {
      has.removeWhere((s) => s is Map && parts.contains(s['id']));
    }
  }

  if (made) {
    final today = plan.today(now);
    final (now: holders, :covering) = cleaningCovered(
      cleaningHolders(plan.people, plan.areas.length, plan.nextNo - 1,
          share: plan.share),
      plan.people,
      plan.awayIn(
          today.isAfter(plan.weekOn) ? today : plan.weekOn, plan.swapsOn),
    );
    for (final (i, area) in plan.areas.indexed) {
      final entry = _entry(entries, area.id);
      if (entry == null || entry['pending_assignment'] != null) continue;
      _give(entry, plan, holders[i], covering: covering[i], now: now);
    }
  }
  _rest(entries, request['takes'], id);
  putCleaningPlan(entries, plan.toJson());
  if (plan.areas.isEmpty) return stopCleaningEntries(entries, id, now);
  return true;
}

Map<dynamic, dynamic> _copy(Map<dynamic, dynamic> entry) =>
    (jsonDecode(jsonEncode(entry)) as Map)..remove(_planKey);

/// An area that came into the plan here, with nobody yet.
Map<dynamic, dynamic> _newArea(CleaningPlan plan, String id, DateTime now) {
  final at = now.toUtc().toIso8601String();
  return <String, dynamic>{
    'chore': <String, dynamic>{
      'id': id,
      'group_id': plan.groupId,
      'name': '',
      'rotation_type': 'fixed',
      'frequency': 'weekly',
      'period_interval': plan.everyWeeks,
      'period_config': <String>[],
      'track_date_only': true,
      'rollover': false,
      'assignment_type': 'round-robin',
      'assignment_config': <String>[],
      'is_active': true,
      'supplies': <String>[],
      'cleaning_plan_id': plan.id,
      'created_at': at,
      'updated_at': at,
    },
    'pending_assignment': null,
    'last_assignment': null,
    'due_status': 'later',
    'assigned_to_me': false,
    'marks': <dynamic>[],
    'subtasks': <dynamic>[],
  };
}

/// Chores the plan says the same as rest while it is there.
void _rest(List<dynamic> entries, Object? chores, String plan) {
  if (chores is! List) return;
  for (final id in chores) {
    if (_entry(entries, id)?['chore'] case final Map chore) {
      chore
        ..['is_active'] = false
        ..['rests_in_plan'] = plan;
    }
  }
}

/// The plan is over: its areas go, and the chores that rested in it are back,
/// due today at the earliest.
bool stopCleaningEntries(List<dynamic> entries, Object? id, DateTime now) {
  if (cleaningPlanIn(entries)?.id != id) return false;
  entries.removeWhere((e) =>
      e is Map &&
      e['chore'] is Map &&
      (e['chore'] as Map)['cleaning_plan_id'] == id);
  for (final e in entries) {
    if (e is! Map || e['chore'] is! Map) continue;
    final chore = e['chore'] as Map;
    if (chore['rests_in_plan'] != id) continue;
    chore
      ..remove('rests_in_plan')
      ..['is_active'] = true;
    final turn = e['pending_assignment'];
    if (turn is! Map) continue;
    final due = DateTime.tryParse('${turn['due_date']}');
    if (due != null && due.isBefore(now)) {
      turn['due_date'] = now.toUtc().toIso8601String();
    }
  }
  return true;
}

/// Two people change places in one week of the plan, or go back ([undo]): in
/// the open week with what is still to do.
bool swapCleaningEntries(
    List<dynamic> entries, Object? planId, Map<dynamic, dynamic> json,
    {bool undo = false}) {
  final plan = cleaningPlanIn(entries);
  if (plan == null || plan.id != planId) return false;
  final swap = CleaningSwap.fromJson(json);
  if (plan.swaps.any((s) => s.id == swap.id) != undo ||
      swap.weekOn.isBefore(plan.weekOn)) {
    return false;
  }
  if (swap.weekOn == plan.weekOn) {
    for (final area in plan.areas) {
      final turn = _entry(entries, area.id)?['pending_assignment'];
      if (turn is! Map || turn['status'] != 'pending') continue;
      final was = [
        turn['user_id'] as String,
        ...?(turn['shared_with'] as List?)?.whereType<String>(),
      ];
      if (was.contains(swap.a) == was.contains(swap.b)) continue;
      final from = was.contains(swap.a) ? swap.a : swap.b;
      final now = cleaningSwapped([was], [(swap.a, swap.b)]).single;
      turn
        ..['user_id'] = now.first
        ..['shared_with'] = now.sublist(1)
        ..['handed_from'] = undo ? null : from
        ..['handed_reason'] = undo ? null : 'given';
    }
  }
  putCleaningPlan(
      entries,
      plan.copyWith(swaps: [
        for (final s in plan.swaps)
          if (s.id != swap.id) s,
        if (!undo) swap,
      ]).toJson());
  return true;
}
