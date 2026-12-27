import 'dart:convert';

import 'package:collection/collection.dart';

import '../models/calendar_models.dart';
import '../models/chore_models.dart';
import '../models/cleaning_models.dart';
import '../services/calendar_service.dart';
import '../services/response_cache_interceptor.dart';
import '../storage/app_database.dart';
import '../utils/chore_day.dart' show dateOnly;
import '../utils/chore_next_due.dart';
import '../utils/cleaning_calendar.dart';
import 'chore_repository.dart';
import 'meal_plan_repository.dart';
import 'outbox_drainer.dart';
import 'server_answers.dart';
import '../utils/silent_failure.dart';

/// Read-through cache for the household calendar.
///
/// Calendar is a range query, so the cache is keyed by window as well as
/// household — a single row per group would be overwritten every time the user
/// paged to another month, which is exactly when a cache is most useful.
///
/// Read-only by design: the calendar is a projection of chores, meal plans and
/// expenses, all of which have their own write paths. Caching it makes the
/// screen render offline; it does not make the calendar itself editable. Meals
/// planned, moved or removed offline are laid over every read (see
/// [MealPlanRepository.applyPendingToCalendar]) so the calendar agrees with
/// the planner before the server has seen the change.
class CalendarRepository {
  final AppDatabase _db;
  final CalendarService _remote;
  final String? Function()? _currentUserId;
  late final _answers = ServerAnswers(_db);

  CalendarRepository({
    required AppDatabase db,
    required CalendarService remote,
    String? Function()? currentUserId,
  })  : _db = db,
        _remote = remote,
        _currentUserId = currentUserId;

  /// Stable cache key for a window. Dates only — the calendar API is
  /// day-granular, so two requests for the same days must share a row.
  static String rangeKey(DateTime from, DateTime to) =>
      '${_day(from)}_${_day(to)}';

  static String _day(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// Events for [from]..[to], refreshed from the network and persisted.
  ///
  /// Returns the cached window instead of throwing when the network fails, so
  /// a calendar opened offline shows the last thing we knew rather than an
  /// error. Rethrows only when there is nothing cached to fall back to —
  /// mirroring `GroupRepository.loadGroups`.
  Future<List<CalendarEvent>> load(
    String groupId,
    DateTime from,
    DateTime to,
  ) async {
    final key = rangeKey(from, to);
    try {
      // Live only: the answer is persisted below, and a stale HTTP body
      // served offline would overwrite a newer cached window.
      List<dynamic>? raw;
      await _answers.save(
        const [...MealPlanRepository.opTypes, ..._choreOpTypes],
        () => ResponseCacheInterceptor.liveOnly(
            () => _remote.getCalendarRaw(groupId, from, to)),
        (answer, asked) async {
          if (!_answers.takes('calendar:$groupId:$key', asked,
              answer: answer)) {
            return;
          }
          await _db.upsertCalendarRange(
            groupId: groupId,
            rangeKey: key,
            eventsJson: jsonEncode(answer),
          );
          raw = answer;
        },
      );
      final saved = raw;
      if (saved == null) return await getCached(groupId, from, to) ?? const [];
      // Other cached windows overlapping this one must not keep showing a
      // housemate's event the server no longer returns (unshared, hidden,
      // deleted). Best effort: the fresh window is already saved.
      try {
        await _dropStaleExternal(groupId, key, from, to, saved);
      } catch (e, st) {
        reportSilentFailure(e, st);
      }
      return await getCached(groupId, from, to) ?? const [];
    } catch (_) {
      final cached = await getCached(groupId, from, to);
      if (cached != null) return cached;
      rethrow;
    }
  }

  /// Forgets every housemate's shared-calendar event in [groupId]'s cached
  /// windows (sent `calendar:external_changed`): what they share has
  /// changed, so nothing cached about it may be shown any more. The next
  /// fetch of each window brings back what is still shared.
  Future<void> forgetExternal(String groupId) =>
      _keepEvents(groupId, (_, e) => !_isExternal(e));

  /// Drops the events [keep] refuses from [groupId]'s cached windows, each
  /// read and written in one step: a window refreshed in between would go
  /// back to what it was.
  Future<void> _keepEvents(
          String groupId, bool Function(String rangeKey, Object? event) keep) =>
      _db.transaction(() async {
        for (final row in await _db.getCalendarRanges(groupId)) {
          final decoded = _decode(row.eventsJson);
          if (decoded == null) continue;
          final kept = decoded.where((e) => keep(row.rangeKey, e)).toList();
          if (kept.length == decoded.length) continue;
          await _db.upsertCalendarRange(
            groupId: groupId,
            rangeKey: row.rangeKey,
            eventsJson: jsonEncode(kept),
          );
        }
      });

  Future<void> _dropStaleExternal(
    String groupId,
    String freshKey,
    DateTime from,
    DateTime to,
    List<dynamic> fresh,
  ) async {
    final freshIds = <String>{
      for (final e in fresh)
        if (_isExternal(e) && (e as Map)['id'] is String) e['id'] as String,
    };
    // The server returns events overlapping [from, to + 1 day).
    final windowStart = DateTime(from.year, from.month, from.day);
    final windowEnd = DateTime(to.year, to.month, to.day + 1);
    await _keepEvents(groupId, (rangeKey, e) {
      if (rangeKey == freshKey || !_isExternal(e)) return true;
      final id = (e as Map)['id'];
      if (id is String && freshIds.contains(id)) return true;
      // Outside the fresh window the server said nothing about it.
      return !_overlaps(e, windowStart, windowEnd);
    });
  }

  static List<dynamic>? _decode(String json) {
    try {
      final decoded = jsonDecode(json);
      return decoded is List ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static Map<dynamic, dynamic>? _decodeMap(String json) {
    try {
      final decoded = jsonDecode(json);
      return decoded is Map ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static bool _isExternal(Object? e) =>
      e is Map && e['type'] == 'external_event';

  /// Whether a raw external event overlaps [start, end) (local days). An
  /// event whose times cannot be read counts as overlapping, so it goes.
  static bool _overlaps(Object? e, DateTime start, DateTime end) {
    try {
      final parsed = CalendarEvent.fromJson((e as Map).cast<String, dynamic>());
      final x = parsed.external;
      if (x == null) return true;
      final s = x.startDay;
      final en = x.endDayExclusive;
      return s.isBefore(end) && en.isAfter(start);
    } catch (_) {
      return true;
    }
  }

  /// The cached window, or null when this range was never fetched.
  ///
  /// Null and empty are deliberately different: "we have never loaded this
  /// month" must not render as "nothing is scheduled".
  Future<List<CalendarEvent>?> getCached(
    String groupId,
    DateTime from,
    DateTime to,
  ) =>
      // In one step: a change that syncs between reading the window and the
      // queue would be in neither.
      _db.transaction(() async {
        final row = await _db.getCalendarRange(groupId, rangeKey(from, to));
        if (row == null) return null;
        try {
          final decoded = jsonDecode(row.eventsJson);
          if (decoded is! List) return null;
          return await _withPendingMeals(
              CalendarService.parseCalendarEvents(decoded), groupId, from, to);
        } catch (_) {
          return null;
        }
      });

  Future<List<CalendarEvent>> _withPendingMeals(
    List<CalendarEvent> events,
    String groupId,
    DateTime from,
    DateTime to,
  ) async {
    final withMeals = MealPlanRepository.applyPendingToCalendar(
      events,
      await MealPlanRepository.pendingChanges(_db),
      groupId: groupId,
      from: from,
      to: to,
    );
    return _withPendingChores(withMeals, groupId, from, to);
  }

  /// Chore ops that change what the calendar shows.
  static const _choreOpTypes = [
    'deleteChore',
    'completeChore',
    'skipChore',
    'undoChore',
    'rescheduleChore',
    // A home screen widget's request; its chore Done counts like the app's.
    'widgetRequest',
    ..._cleaningOpTypes,
  ];

  /// Changes of the cleaning plan, whose areas the calendar shows week by
  /// week (plans/076).
  static const _cleaningOpTypes = [
    'saveCleaningPlan',
    'stopCleaningPlan',
    'swapCleaningWeek',
    'undoCleaningSwap',
  ];

  /// [events] with the chore changes still in the outbox laid over them, in
  /// the order they were made, as the chores tab shows them. The server lists
  /// only turns still to do, so a chore deleted, done or skipped here is no
  /// longer due (an undo brings a done or skipped one back), and a
  /// rescheduled one moves to its new day, or out of a window without it.
  /// A repeating chore done or skipped here shows its next turn, as the
  /// server will make it when the tap arrives (the chore's rule from then,
  /// the next person in the rotation).
  Future<List<CalendarEvent>> _withPendingChores(
    List<CalendarEvent> events,
    String groupId,
    DateTime from,
    DateTime to,
  ) async {
    final deleted = <String>{};
    final done = <String>{};
    final doneAt = <String, DateTime>{};
    final skippedLast = <String>{};
    final movedTo = <String, DateTime>{};
    final chores = await _cachedChores(groupId);
    final areas = {
      for (final c in chores)
        if (c.isArea) c.chore.id,
    };
    var cleaning = false;
    for (final op in await _db.getOutboxOpsByTypes(_choreOpTypes)) {
      // Malformed ops are the drainer's problem.
      final payload = _decodeMap(op.payloadJson);
      if (_cleaningOpTypes.contains(op.type)) {
        cleaning |= payload?['groupId'] == groupId &&
            outboxChangeShows(op, madeHere: false);
        continue;
      }
      final id = payload?['choreId'];
      if (id is! String) continue;
      if (areas.contains(id)) {
        cleaning = true;
        continue;
      }
      // Refused, a change waits in the sync sheet; the chore stays as the
      // server holds it.
      if (!outboxChangeShows(op, madeHere: id.startsWith('local-'))) continue;
      final type = op.type == 'widgetRequest'
          ? (payload?['type'] == 'chore.complete' ? 'completeChore' : null)
          : op.type;
      switch (type) {
        case 'deleteChore':
          deleted.add(id);
        case 'completeChore' || 'skipChore':
          done.add(id);
          doneAt[id] = op.createdAt.toLocal();
          if (type == 'skipChore') {
            skippedLast.add(id);
          } else {
            skippedLast.remove(id);
          }
        case 'undoChore':
          done.remove(id);
        case 'rescheduleChore':
          final due = DateTime.tryParse(payload?['dueDate'] as String? ?? '');
          if (due != null) movedTo[id] = due.toLocal();
      }
    }
    final first = DateTime(from.year, from.month, from.day);
    final last = DateTime(to.year, to.month, to.day);
    if (cleaning) {
      events = _withOwnCleaning(events, chores, first: first, last: last);
    }
    if (deleted.isEmpty && done.isEmpty && movedTo.isEmpty) return events;

    final out = <CalendarEvent>[];
    for (final e in events) {
      final id = e.type == CalendarEventType.chore ? e.chore?.choreId : null;
      if (id == null) {
        out.add(e);
        continue;
      }
      if (deleted.contains(id) || done.contains(id)) continue;
      final due = movedTo[id];
      if (due == null) {
        out.add(e);
        continue;
      }
      // Local midnight, so the calendar's toLocal() bucketing keeps the day.
      final day = DateTime(due.year, due.month, due.day);
      if (day.isBefore(first) || day.isAfter(last)) continue;
      out.add(CalendarEvent(
        id: e.id,
        type: e.type,
        title: e.title,
        date: day,
        groupId: e.groupId,
        chore: e.chore,
      ));
    }
    if (done.isEmpty) return out;

    for (final entry in chores) {
      final id = entry.chore.id;
      final at = doneAt[id];
      if (!done.contains(id) || deleted.contains(id) || at == null) continue;
      // The server makes no next turn for a chore nobody is assigned to.
      if (entry.chore.assignmentType == 'no-assignment') continue;
      // A skip here leaves the next turn, on its own day, in the cache.
      final next = skippedLast.contains(id)
          ? entry.pendingAssignment?.dueDate?.toLocal()
          : nextChoreDue(at, entry.chore,
              turnDue: entry.pendingAssignment?.dueDate);
      if (next == null) continue;
      final day = DateTime(next.year, next.month, next.day);
      if (day.isBefore(first) || day.isAfter(last)) continue;
      out.add(CalendarEvent(
        id: 'next-$id',
        type: CalendarEventType.chore,
        title: entry.chore.name,
        date: day,
        groupId: groupId,
        chore: CalendarChore(
          choreId: id,
          assignmentId: '',
          userId: entry.nextAssigneeUserId ?? '',
          status: 'pending',
        ),
      ));
    }
    return out;
  }

  /// [events] with the reader's areas from this week on as this device has
  /// the cleaning plan, a change still on its way included.
  List<CalendarEvent> _withOwnCleaning(
      List<CalendarEvent> events, List<CurrentChore> chores,
      {required DateTime first, required DateTime last}) {
    final me = _currentUserId?.call() ??
        events
            .firstWhereOrNull((e) => e.chore?.cleaningPlanId != null)
            ?.chore
            ?.userId;
    if (me == null) return events;
    final plan = cleaningPlanOf(chores);
    return [
      for (final e in events)
        if (e.chore?.cleaningPlanId == null ||
            (plan != null && dateOnly(e.date).isBefore(plan.weekOn)))
          e,
      ...cleaningWeeksOf(me, chores, first: first, last: last),
    ];
  }

  /// The chores tab's cached chores of [groupId]; none when unreadable.
  Future<List<CurrentChore>> _cachedChores(String groupId) async =>
      ChoreRepository.readKept(
          (await _db.getCurrentChoresOnce(groupId))?.choresJson);
}
