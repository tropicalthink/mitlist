import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart' show DioException, Response;
import 'package:drift/drift.dart' show CustomExpression, OrderingTerm;
import 'package:uuid/uuid.dart';

import '../models/chore_models.dart';
import '../services/api_error_mapper.dart';
import '../services/chore_service.dart';
import '../services/product_events.dart';
import '../services/response_cache_interceptor.dart';
import '../services/sse_service.dart';
import '../storage/app_database.dart';
import '../utils/calendar_days.dart';
import '../utils/chore_next_due.dart';
import '../utils/coalesced_refresh.dart';
import 'list_repository.dart';
import 'outbox_drainer.dart';
import 'server_answers.dart';
import 'outbox_error_classifier.dart';
import '../utils/silent_failure.dart';

/// Outcome of an offline-first chore create.
///
/// [synced] distinguishes "the server has this and assigned it" from "queued
/// locally", which is the difference between naming the next assignee and
/// staying quiet about it.
class ChoreCreateResult {
  final Chore chore;
  final bool synced;
  const ChoreCreateResult({required this.chore, required this.synced});
}

class ChoreRepository {
  final AppDatabase _db;
  final ChoreService _remote;
  final Uuid _uuid;

  /// Production hook for the sync session: told when a write queued an op,
  /// instead of draining right away. See [_afterLocalWrite].
  final void Function()? _onLocalWrite;

  /// Groups whose chores were written during the current sync session. The
  /// session's drain refreshes them afterwards, as [_drainAndRefresh] does for
  /// an immediate sync, so server-owned state (rotation, due status) catches up.
  final Set<String> _refreshAfterDrain = {};

  SseService? _sseService;
  StreamSubscription<SseEvent>? _sseSub;
  String? _sseGroupId;

  /// Chore events carry only ids, so each one means a refetch of the current
  /// chores. A burst of them (a housemate ticking off a few) costs one fetch.
  late final _sseRefreshes =
      CoalescedRefresh<String>((groupId) => refreshCurrentChores(groupId));

  /// Chore ops, all drained in one createdAt-ordered pass and replayed in the
  /// same order over every server snapshot (see [_withPendingOps]).
  static const List<String> _choreOpTypes = [
    'createChore',
    'updateChore',
    'deleteChore',
    'completeChore',
    'skipChore',
    'rescheduleChore',
    'undoChore',
    'answerChoreOffer',
  ];

  static const List<String> _subtaskOpTypes = [
    'createChoreSubtask',
    'updateChoreSubtask',
    'deleteChoreSubtask',
  ];

  /// Prefix of the optimistic assignment a completion or skip gives a chore
  /// the server has not assigned yet (an offline create), so the queue can
  /// settle it like any other chore.
  static const String _localAssignmentPrefix = 'local-assignment-';

  ChoreRepository({
    required AppDatabase db,
    required ChoreService remote,
    Uuid? uuid,
    void Function()? onLocalWrite,
  })  : _db = db,
        _remote = remote,
        _uuid = uuid ?? const Uuid(),
        _onLocalWrite = onLocalWrite;

  static bool _isLocalId(String id) => id.startsWith('local-');

  late final _answers = ServerAnswers(_db);

  /// Temp id → server id for creates that synced during this run.
  ///
  /// Screens hold on to the id they rendered, so a tap on a chore or subtask
  /// created offline can arrive after its create already synced and its
  /// queued ops were retargeted. Without this the new op would carry the dead
  /// `local-` id, which the server can never resolve.
  final Map<String, String> _idRemap = {};

  /// The server id [id] ended up with if it was a local id that has synced,
  /// otherwise [id] itself.
  String resolveId(String id) => _idRemap[id] ?? _db.syncedIds[id] ?? id;

  // ---------------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------------

  Stream<List<CurrentChore>> watchCurrentChores(String groupId) {
    return _db
        .watchCurrentChores(groupId)
        .map((row) => _decode(row?.choresJson));
  }

  Future<List<CurrentChore>> getCurrentChoresOnce(String groupId) async {
    final row = await _db.getCurrentChoresOnce(groupId);
    return _decode(row?.choresJson);
  }

  /// The cached chore [choreId] in [groupId], queued edits included, or null.
  ///
  /// The detail and edit sheets start from this rather than a fresh fetch, so
  /// both work offline and show an edit made offline instead of the server's
  /// older copy.
  Future<CurrentChore?> getCachedChore(String groupId, String choreId) async {
    for (final c in await getCurrentChoresOnce(groupId)) {
      // Its create may have been answered while the cache was read.
      if (resolveId(c.chore.id) == resolveId(choreId)) return c;
    }
    return null;
  }

  /// Pulls the server's chores into the cache, queued ops replayed on top.
  ///
  /// Live only: offline this throws instead of being answered from the HTTP
  /// response cache, whose older body would overwrite the cache (see
  /// [ResponseCacheInterceptor.liveOnly]). Callers keep showing the cache.
  Future<void> refreshCurrentChores(String groupId) async {
    await _answers.save(
      const [..._choreOpTypes, _widgetOpType],
      () => ResponseCacheInterceptor.liveOnly(
          () => _remote.listCurrentChores(groupId)),
      (answer, asked) async {
        if (!_answers.takes('chores:$groupId', asked, answer: answer)) return;
        final entries = answer.map((c) => _encodeCurrentChore(c)).toList();
        await _db.upsertCurrentChores(
          groupId: groupId,
          choresJson: jsonEncode(await _withPendingOps(groupId, entries)),
        );
      },
    );
  }

  /// Takes out of [serverEntries] what the creates among [ops] made there
  /// although their answer was lost: listed beside the one shown here, each
  /// would be on screen twice until the create is answered. A twin has the
  /// same [name] and is not among the [cached] entries yet.
  static void _hideTwins(
    List<dynamic> serverEntries,
    List<dynamic> cached,
    Iterable<OutboxOp> ops, {
    required String? Function(Map<String, dynamic> payload) nameOf,
    required Map? Function(dynamic entry) thing,
    required String nameKey,
  }) {
    final unanswered = [
      for (final op in ops)
        if (outboxOpMayHaveLanded(op))
          if (_decodePayload(op.payloadJson) case final payload?)
            if (nameOf(payload) case final name?) name,
    ];
    if (unanswered.isEmpty) return;
    final known = {for (final e in cached) thing(e)?['id']};
    for (final name in unanswered) {
      final twin = serverEntries.indexWhere((e) {
        final t = thing(e);
        return t != null && t[nameKey] == name && !known.contains(t['id']);
      });
      if (twin >= 0) serverEntries.removeAt(twin);
    }
  }

  /// Replays every still-queued chore op onto a server snapshot.
  ///
  /// The cache is one JSON blob, so a refresh is a wholesale overwrite — unlike
  /// the row-backed tables there is no per-entity merge. Without this, any
  /// refresh landing before the drain (an SSE chore event from another member,
  /// the refresh after completing a different chore, or the offline response
  /// cache answering for the network) would undo what the user just did while
  /// its op still sits in the outbox: a created chore vanishes, a completed
  /// one comes back, a deleted one reappears. Ops are dropped as they sync, so
  /// each stops being replayed exactly when the server starts reflecting it.
  Future<List<dynamic>> _withPendingOps(
    String groupId,
    List<dynamic> serverEntries,
  ) async {
    final ops = await _pendingOps([..._choreOpTypes, _widgetOpType]);
    _hideTwins(
      serverEntries,
      _decodeList((await _db.getCurrentChoresOnce(groupId))?.choresJson),
      ops.where((op) => op.type == 'createChore'),
      nameOf: (p) => p['groupId'] == groupId && p['request'] is Map
          ? (p['request'] as Map)['name'] as String?
          : null,
      thing: (e) => e is Map && e['chore'] is Map ? e['chore'] as Map : null,
      nameKey: 'name',
    );
    for (final op in ops) {
      final payload = _decodePayload(op.payloadJson);
      if (payload == null) continue;
      if (op.type == 'createChore' && payload['groupId'] != groupId) continue;
      if (op.type == _widgetOpType && !_isWidgetDone(op, payload)) continue;
      // Refused, a change waits in the sync sheet; the chore shows as the
      // server holds it.
      final choreId = payload['choreId'] as String? ?? op.entityId ?? '';
      if (op.type != 'createChore' &&
          !outboxChangeShows(op, madeHere: _isLocalId(choreId))) {
        continue;
      }
      try {
        if (op.type == _widgetOpType) {
          _applyChoreOp(
              serverEntries, 'completeChore', {'choreId': op.entityId});
          continue;
        }
        _applyChoreOp(serverEntries, op.type, payload);
      } catch (_) {
        // A malformed op is the drainer's problem, not the cache's.
      }
    }
    return serverEntries;
  }

  /// Queued ops of [types] in the order the drainer sends them. rowid breaks
  /// ties inside one second (createdAt is stored in whole seconds), so a
  /// complete and its undo replay in the order they were made.
  Future<List<OutboxOp>> _pendingOps(List<String> types) {
    return (_db.select(_db.outboxOps)
          ..where((t) => t.type.isIn(types))
          ..orderBy([
            (t) => OrderingTerm(expression: t.createdAt),
            (_) => OrderingTerm(
                  expression: const CustomExpression<int>('rowid'),
                ),
          ]))
        .get();
  }

  // ---------------------------------------------------------------------------
  // Chore writes (optimistic cache patch + outbox op)
  // ---------------------------------------------------------------------------

  /// Queues a chore for creation and shows it immediately.
  ///
  /// The server owns rotation, so offline we cannot know who the chore lands
  /// on: the optimistic entry carries a null `pending_assignment`, which
  /// `chores_screen` already renders as an unassigned queue row.
  ///
  /// [syncWindow] lets a caller wait briefly for the create to reach the
  /// server, so an online creation can still report who the chore landed on.
  /// Expiring is not a failure — the op stays queued either way; the result
  /// just reports [ChoreCreateResult.synced] as false so the caller can avoid
  /// promising an assignee it does not know.
  Future<ChoreCreateResult> createOfflineFirst(
    CreateChoreRequest req, {
    Duration syncWindow = Duration.zero,
  }) async {
    final localId = 'local-${_uuid.v4()}';
    final opId = _uuid.v4();
    final payload = {
      'localId': localId,
      'groupId': req.groupId,
      'request': req.toJson(),
    };
    await _db.transaction(() async {
      await _db.enqueueOutbox(
        id: opId,
        type: 'createChore',
        payload: payload,
        idempotencyKey: 'createChore:$localId',
        entityType: 'chore',
        entityId: localId,
      );
      await _patchCache(
          req.groupId, (e) => _applyChoreOp(e, 'createChore', payload));
    });

    // Product events (plans/048 stage 8): the first thing added in a
    // household created or joined on this install.
    unawaited(ProductEvents.instance.noteItemAdded(req.groupId, 'chore'));

    final local = _localChore(localId, req).chore;
    if (syncWindow == Duration.zero) {
      _afterLocalWrite(req.groupId);
      return ChoreCreateResult(chore: local, synced: false);
    }

    // Register interest *before* draining: the drain handler only records a
    // mapping when someone is waiting for it, so creates that sync later via
    // the coordinator don't accumulate entries nobody ever reads.
    _awaitingSync.add(localId);
    try {
      await _drainAndRefresh(req.groupId).timeout(syncWindow);
    } on TimeoutException {
      // Still queued; the coordinator finishes it.
    } catch (_) {
      // A failed sync stays queued or in _failedCreates, which the lines below read.
    }

    _awaitingSync.remove(localId);
    final failure = _failedCreates.remove(localId);
    if (failure != null) {
      // The editor still owns the draft: remove the rejected optimistic copy
      // so retrying from that editor cannot leave a duplicate in the outbox.
      await _db.transaction(() async {
        await _db.deleteOutboxOp(opId);
        await _db.deleteLocalEntity('chore', localId);
      });
      Error.throwWithStackTrace(failure, StackTrace.current);
    }
    final serverId = _syncedCreates.remove(localId);
    return ChoreCreateResult(
      chore: serverId == null ? local : _withId(local, serverId),
      synced: serverId != null,
    );
  }

  /// Local ids whose creator is currently blocked on [createOfflineFirst]'s
  /// sync window. Gates [_syncedCreates] so the map stays empty in the common
  /// case (a create that syncs later, via the coordinator, with no one
  /// waiting) instead of growing for the repository's whole lifetime.
  final Set<String> _awaitingSync = {};

  /// Local id → server id, recorded only for ids in [_awaitingSync] and
  /// removed as soon as the waiter reads it.
  final Map<String, String> _syncedCreates = {};
  final Map<String, Object> _failedCreates = {};

  Chore _withId(Chore c, String id) => Chore(
        id: id,
        groupId: c.groupId,
        name: c.name,
        description: c.description,
        rotationType: c.rotationType,
        frequency: c.frequency,
        periodInterval: c.periodInterval,
        periodConfig: c.periodConfig,
        startDate: c.startDate,
        trackDateOnly: c.trackDateOnly,
        rollover: c.rollover,
        assignmentType: c.assignmentType,
        assignmentConfig: c.assignmentConfig,
        isActive: c.isActive,
        supplies: c.supplies,
        category: c.category,
        effort: c.effort,
        createdAt: c.createdAt,
        updatedAt: c.updatedAt,
      );

  /// The optimistic shape of a not-yet-created chore.
  CurrentChore _localChore(String localId, CreateChoreRequest req) {
    final now = DateTime.now();
    return CurrentChore(
      chore: Chore(
        id: localId,
        groupId: req.groupId,
        name: req.name,
        description: req.description,
        rotationType: req.rotationType,
        frequency: req.frequency,
        periodInterval: req.periodInterval,
        periodConfig: req.periodConfig,
        startDate: req.startDate,
        trackDateOnly: req.trackDateOnly,
        rollover: req.rollover,
        assignmentType: req.assignmentType,
        assignmentConfig: req.assignmentConfig,
        isActive: req.isActive,
        supplies: req.supplies,
        category: req.category,
        effort: req.effort,
        createdAt: now,
        updatedAt: now,
      ),
      pendingAssignment: null,
      lastAssignment: null,
      dueStatus: _deriveDueStatus(req.startDate ?? now),
      assignedToMe: false,
    );
  }

  /// Saves an edit of [existing] locally and queues the PATCH.
  ///
  /// The backend replaces name, schedule and assignment wholesale, so [req]
  /// must be the full chore (see `ChoreCreationSheet._onSaveEdit`). An edit of
  /// a chore still waiting for its create is queued behind that create and
  /// retargeted to the server id when it lands.
  Future<void> updateOfflineFirst(Chore existing, UpdateChoreRequest req) =>
      _queueChoreOp(
        type: 'updateChore',
        choreId: existing.id,
        groupId: existing.groupId,
        payload: {'groupId': existing.groupId, 'request': req.toJson()},
      );

  /// Removes a chore locally and queues its delete.
  ///
  /// A chore the server cannot have has nothing to delete there: its queued
  /// create and everything queued against it are simply dropped. If that
  /// create is already in flight, the create handler notices its op is gone
  /// and deletes the server copy (see the `createChore` handler). A create
  /// that went out unanswered may have landed: it stays, and the delete is
  /// queued behind it under the local id.
  Future<void> deleteOfflineFirst(String choreId,
      {required String groupId, String? name}) async {
    final dropped = await _db.transaction(() async {
      final id = resolveId(choreId);
      if (!_isLocalId(id)) return false;
      var sent = false;
      for (final op
          in await _pendingOps([..._choreOpTypes, ..._subtaskOpTypes])) {
        final payload = _decodePayload(op.payloadJson);
        if (op.entityId != id && payload?['choreId'] != id) continue;
        if (op.type == 'createChore') {
          if (!await dropCreateIfUnsent(_db, op)) sent = true;
          continue;
        }
        await _db.deleteOutboxOp(op.id);
      }
      if (!sent) await _patchCache(groupId, (e) => _removeChore(e, id));
      return !sent;
    });
    if (dropped) return;
    await _queueChoreOp(
      type: 'deleteChore',
      choreId: choreId,
      groupId: groupId,
      payload: {'groupId': groupId, if (name != null) 'name': name},
      // One delete per chore: a retry after a lost response must replay, not
      // turn into a 404.
      keyPerChore: true,
    );
  }

  /// Marks the open turn done, by the reader or by [doneBy], a housemate.
  Future<void> completeOfflineFirst(String choreId,
          {String? groupId, String? doneBy}) =>
      _queueChoreOp(
        type: 'completeChore',
        choreId: choreId,
        groupId: groupId,
        payload: {if (doneBy != null) 'doneBy': doneBy},
        namesTurn: true,
      );

  /// Shows a chore completed outside the app (a home screen widget,
  /// plans/047) in the cache. The completion request is queued separately,
  /// so nothing is enqueued here.
  Future<void> applyExternalCompletion(String groupId, String choreId) =>
      _patchCache(
        groupId,
        (e) => _applyChoreOp(e, 'completeChore', {'choreId': choreId}),
      );

  Future<void> skipOfflineFirst(String choreId,
          {String? reason, String? groupId}) =>
      _queueChoreOp(
        type: 'skipChore',
        choreId: choreId,
        groupId: groupId,
        payload: {if (reason != null) 'reason': reason},
        namesTurn: true,
      );

  Future<void> rescheduleOfflineFirst(String choreId, DateTime dueDate,
          {String? groupId}) =>
      _queueChoreOp(
        type: 'rescheduleChore',
        choreId: choreId,
        groupId: groupId,
        payload: {'dueDate': dueDate.toUtc().toIso8601String()},
      );

  /// Gives the open turn to [toUserId], or lets the reader ([me]) take it.
  Future<void> handTurnOfflineFirst(String choreId, String toUserId,
          {String? groupId, String? me}) =>
      _queueChoreOp(
        type: 'rescheduleChore',
        choreId: choreId,
        groupId: groupId,
        payload: {'assigneeId': toUserId, 'toMe': toUserId == me},
      );

  /// Takes a chore off the household's plate without forgetting it, or puts
  /// it back ([active]).
  Future<void> setActiveOfflineFirst(Chore chore, {required bool active}) =>
      updateOfflineFirst(
        chore,
        UpdateChoreRequest(
          isActive: active,
          // Left out, these two are cleared.
          description: chore.description ?? '',
          category: chore.category ?? '',
        ),
      );

  /// Answers the server's [offer] about [chore]; a yes shows at once.
  Future<void> answerOfferOfflineFirst(Chore chore, ChoreOffer offer,
          {required bool yes, required String me}) =>
      _queueChoreOp(
        type: 'answerChoreOffer',
        choreId: chore.id,
        groupId: chore.groupId,
        payload: {
          'offer': offer.toJson(),
          'yes': yes,
          if (yes) 'request': offer.answered(chore, me: me).toJson(),
        },
      );

  /// Takes back the last Done or Skip of [choreId].
  ///
  /// One not sent yet is withdrawn: nothing goes out, so it cannot take
  /// back a housemate's Done made meanwhile. Otherwise an undo is queued
  /// naming the turn it takes back, which the server refuses once the
  /// chore has moved past it: [turnId], the one the screen shows, a
  /// housemate's too, else the one finished on this device. (Undoing a
  /// housemate's from the chore's sheet named the reader's own before it:
  /// the server refused, and nothing said so.)
  Future<void> undoOfflineFirst(String choreId,
      {String? groupId, String? turnId}) async {
    final id = resolveId(choreId);
    // The last Done may be a home screen widget's: those go out after the
    // app's own ops, so an undo queued here would reach the server first
    // and take back the Done before it.
    final widgetDone = await _lastFinish(id);
    if (widgetDone != null && widgetDone.type == _widgetOpType) {
      if (await (withdrawWidgetDone?.call(id) ?? Future.value(false))) {
        if (groupId != null) {
          await _patchCache(groupId, (entries) {
            final entry = _entryFor(entries, id);
            return entry != null && _unfinish(entry, id);
          });
        }
        _finishedTurn.remove(id);
        return;
      }
      // Tried already, so maybe done on the server: undo that turn only.
      final path = _decodePayload(widgetDone.payloadJson)?['path'];
      final turn = path is String
          ? Uri.tryParse(path)?.queryParameters['assignment_id']
          : null;
      _finishedTurn.remove(id);
      await _queueChoreOp(
        type: 'undoChore',
        choreId: choreId,
        groupId: groupId,
        payload: {if (turn != null) 'assignmentId': turn},
      );
      return;
    }
    // Claimed like a drain (no await before the claim), so no drain can
    // pick the op up while it is being withdrawn. During a drain the op may
    // be on its way: undo it on the server instead.
    if (_draining == null) {
      final withdrawal = _withdrawUnsentFinish(id, groupId);
      _draining = withdrawal;
      bool? withdrawn;
      try {
        withdrawn = await withdrawal;
      } finally {
        if (identical(_draining, withdrawal)) _draining = null;
      }
      if (withdrawn == true) {
        _finishedTurn.remove(id);
        return;
      }
    }
    final finishedHere = _finishedTurn.remove(id);
    final turn = turnId ?? finishedHere;
    await _queueChoreOp(
      type: 'undoChore',
      choreId: choreId,
      groupId: groupId,
      payload: {if (turn != null) 'assignmentId': turn},
    );
  }

  /// The outbox type of a home screen widget's request
  /// (`WidgetOpsRepository.outboxType`); a chore Done among them is
  /// replayed and undone like the app's own.
  static const _widgetOpType = 'widgetRequest';

  /// A queued widget request that is a chore Done.
  static bool _isWidgetDone(OutboxOp op, Map<String, dynamic>? payload) =>
      op.type == _widgetOpType &&
      op.entityType == 'chore' &&
      payload?['type'] == 'chore.complete';

  /// Whether a widget's Done of [choreId] is still queued.
  Future<bool> _widgetDoneQueued(String choreId) async {
    for (final op in await _db.getOutboxOpsByType(_widgetOpType)) {
      if (op.entityId == choreId &&
          _isWidgetDone(op, _decodePayload(op.payloadJson))) {
        return true;
      }
    }
    return false;
  }

  /// A widget's Done of [choreId] was answered. Refused, it never
  /// happened, so the undo queued after it is dropped; accepted, that undo
  /// goes now.
  Future<void> afterWidgetDone(String choreId, {required bool refused}) async {
    final undos = [
      for (final op in await _db.getOutboxOpsByType('undoChore'))
        if (op.entityId == choreId) op,
    ];
    if (undos.isEmpty) return;
    if (refused) {
      await _db.deleteOutboxOp(undos.first.id);
      return;
    }
    await drainOutboxOnce();
  }

  /// The chore's last queued Done or Skip, the app's or a widget's.
  Future<OutboxOp?> _lastFinish(String id) async {
    OutboxOp? last;
    for (final op in await _pendingOps([..._choreOpTypes, _widgetOpType])) {
      if (op.entityId != id) continue;
      if (op.type == 'completeChore' ||
          op.type == 'skipChore' ||
          _isWidgetDone(op, _decodePayload(op.payloadJson))) {
        last = op;
      }
    }
    return last;
  }

  /// The turn each chore's last Done or Skip finished, for its undo.
  final Map<String, String> _finishedTurn = {};

  /// Withdraws a home screen widget's Done of a chore not sent yet (set by
  /// the widget ops repository, which owns those ops). Whether it did.
  Future<bool> Function(String choreId)? withdrawWidgetDone;

  /// Deletes the chore's last queued Done or Skip if it was never tried
  /// (one tried may have reached the server) and puts the cache back.
  /// Whether it did; null when the chore has no queued op at all.
  Future<bool?> _withdrawUnsentFinish(String id, String? groupId) async {
    // (A widget's Done is handled by undoOfflineFirst.)
    bool? withdrawn;
    await _db.transaction(() async {
      final ops = [
        for (final op in await _pendingOps(_choreOpTypes))
          if (op.entityId == id) op,
      ];
      if (ops.isEmpty) return;
      withdrawn = false;
      final last = ops.last;
      if (last.type != 'completeChore' && last.type != 'skipChore') return;
      if (outboxOpMayHaveLanded(last)) return;
      final payload = _decodePayload(last.payloadJson) ?? const {};
      final afterSkip = last.type == 'completeChore' &&
          ops.length > 1 &&
          ops[ops.length - 2].type == 'skipChore';
      await _db.deleteOutboxOp(last.id);
      if (groupId != null) {
        await _patchCache(groupId, (entries) {
          final entry = _entryFor(entries, id);
          if (entry == null) return false;
          return afterSkip
              ? _unDoneAfterSkip(entry, payload)
              : _unfinish(entry, id);
        });
      }
      withdrawn = true;
    });
    return withdrawn;
  }

  /// Puts back a turn skipped here whose next turn was then marked done.
  static bool _unDoneAfterSkip(Map entry, Map payload) {
    final pending = entry['pending_assignment'];
    if (pending is! Map) return false;
    if (payload['skippedBy'] is String) {
      entry['next_assignee_user_id'] = pending['user_id'];
      pending['user_id'] = payload['skippedBy'];
    }
    pending['status'] = 'skipped';
    pending['completed_at'] = null;
    return true;
  }

  /// Where a turn skipped here keeps its own day while the cache shows the
  /// next turn's (raw cache only; the models ignore it).
  static const _skippedDueKey = 'skipped_due_date';

  /// Puts a turn done or skipped here back as pending, on its own day.
  static bool _unfinish(Map entry, String choreId) {
    final pending = entry['pending_assignment'];
    if (pending is Map && pending.containsKey(_skippedDueKey)) {
      pending['due_date'] = pending.remove(_skippedDueKey);
    }
    return _setAssignmentStatus(entry, choreId, 'pending');
  }

  /// Patches the cached chores of [groupId] with the op and queues it, as one
  /// atomic local change, then opens the sync session.
  ///
  /// Without [groupId] the op is only queued: there is no cache to patch and
  /// nothing to refresh afterwards.
  ///
  /// With [namesTurn] the op carries the turn the cache shows
  /// (`assignmentId`), so a tap sent after a housemate finished that turn is
  /// refused by the server instead of completing or skipping the next
  /// person's.
  ///
  /// The idempotency key defaults to one per op. Keying a completion on the
  /// chore alone made the server replay the *first* completion for every
  /// later one within its 7-day window: a daily chore done on Tuesday was
  /// answered with Monday's stored response and never recorded.
  Future<void> _queueChoreOp({
    required String type,
    required String choreId,
    String? groupId,
    Map<String, dynamic> payload = const {},
    bool keyPerChore = false,
    bool namesTurn = false,
  }) async {
    final opId = _uuid.v4();
    late final String id;
    late final Map<String, dynamic> full;
    await _db.transaction(() async {
      // The id it has as the op is written: a create that syncs meanwhile
      // retargets only the ops already queued.
      id = resolveId(choreId);
      // The group lets a discarded op refetch what it changed.
      full = {
        ...payload,
        'choreId': id,
        if (groupId != null) 'groupId': groupId,
      };
      // An undo still queued puts the turn before the one shown back, and
      // the one shown goes with it: a Done or Skip after it is of that
      // earlier turn, named when the undo names it. Naming the turn shown,
      // the server answered "already done" and the tap was lost.
      final undone = namesTurn ? await _turnAQueuedUndoReopens(id) : null;
      if (groupId != null) {
        await _patchCache(groupId, (e) {
          if (namesTurn) {
            final turn =
                undone == null ? _serverTurnId(_entryFor(e, id)) : undone.turn;
            if (turn != null) full['assignmentId'] = turn;
          }
          return _applyChoreOp(e, type, full);
        });
      }
      await _db.enqueueOutbox(
        id: opId,
        type: type,
        payload: full,
        idempotencyKey: keyPerChore ? '$type:$id' : '$type:$id:$opId',
        entityType: 'chore',
        entityId: id,
      );
    });
    if (namesTurn) {
      final turn = full['assignmentId'];
      if (turn is String) {
        _finishedTurn[id] = turn;
      } else {
        _finishedTurn.remove(id);
      }
    }
    if (groupId != null) _afterLocalWrite(groupId);
  }

  /// The newest undo of [choreId] still queued, with the turn it puts back
  /// when it names one; null when none is queued.
  Future<({String? turn})?> _turnAQueuedUndoReopens(String choreId) async {
    ({String? turn})? last;
    for (final op in await _db.getOutboxOpsByType('undoChore')) {
      final payload = _decodePayload(op.payloadJson);
      if (op.entityId != choreId && payload?['choreId'] != choreId) continue;
      final turn = payload?['assignmentId'];
      last = (turn: turn is String ? turn : null);
    }
    return last;
  }

  // ---------------------------------------------------------------------------
  // Cache patching (shared by optimistic writes and replay)
  // ---------------------------------------------------------------------------

  /// Reads the cached chores of [groupId], lets [patch] edit the raw JSON and
  /// writes it back when it reports a change. Patches raw JSON in place to
  /// avoid round-tripping through the models (and so it tolerates partial
  /// entries). Best-effort: the drain + refresh reconciles.
  Future<void> _patchCache(
    String groupId,
    bool Function(List<dynamic> entries) patch,
  ) =>
      _db.transaction(() => _patchCachedEntries(groupId, patch));

  Future<void> _patchCachedEntries(
    String groupId,
    bool Function(List<dynamic> entries) patch,
  ) async {
    try {
      final row = await _db.getCurrentChoresOnce(groupId);
      final raw = row?.choresJson;
      List<dynamic> entries;
      try {
        final decoded = raw == null || raw.isEmpty ? null : jsonDecode(raw);
        entries = decoded is List ? decoded : <dynamic>[];
      } catch (_) {
        entries = <dynamic>[];
      }
      if (!patch(entries)) return;
      await _db.upsertCurrentChores(
        groupId: groupId,
        choresJson: jsonEncode(entries),
      );
    } catch (_) {
      // Cache patch is best-effort; the drain + refresh reconciles.
    }
  }

  /// Applies one queued chore op to the raw cached entries. Returns whether
  /// anything changed.
  bool _applyChoreOp(
    List<dynamic> entries,
    String type,
    Map<String, dynamic> payload,
  ) {
    if (type == 'createChore') {
      final localId = payload['localId'] as String?;
      final rawReq = payload['request'];
      if (localId == null || rawReq is! Map) return false;
      if (_entryFor(entries, localId) != null) return false;
      final req = CreateChoreRequest.fromJson(rawReq.cast<String, dynamic>());
      entries.add(_encodeCurrentChore(_localChore(localId, req)));
      return true;
    }

    final choreId = payload['choreId'];
    if (choreId is! String) return false;
    if (type == 'deleteChore') return _removeChore(entries, choreId);

    final entry = _entryFor(entries, choreId);
    if (entry == null) return false;
    switch (type) {
      case 'updateChore':
        final request = payload['request'];
        final chore = entry['chore'];
        if (request is! Map || chore is! Map) return false;
        _applyChoreEdit(chore, request);
        return true;
      case 'completeChore':
        if (_turnIsOver(entry, payload)) return false;
        // Done on a turn skipped here: the row shows the next person's turn,
        // and that is the turn the server will complete.
        // Its day is already that turn's (see skipChore).
        final pending = entry['pending_assignment'];
        if (pending is Map &&
            pending['status'] == 'skipped' &&
            entry['next_assignee_user_id'] is String) {
          payload['skippedBy'] ??= pending['user_id'];
          pending['user_id'] = entry['next_assignee_user_id'];
          entry['next_assignee_user_id'] = null;
        }
        return _setAssignmentStatus(entry, choreId, 'completed',
            by: payload['doneBy'] as String?);
      case 'skipChore':
        if (_turnIsOver(entry, payload)) return false;
        // The turn now shown is the one the server makes for the skip (the
        // next person's, on the chore's next occasion after the skipped
        // day), so the row, Move to tomorrow and a Done after it work on
        // that turn. The skipped day is kept for an undo. The day is
        // recorded with the op, so a replay keeps it.
        final pending = entry['pending_assignment'];
        if (pending is Map && pending['status'] != 'skipped') {
          if (!payload.containsKey('nextTurnDue')) {
            payload['nextTurnDue'] = _turnAfterSkip(entry, pending['due_date']);
          }
          final next = payload['nextTurnDue'];
          if (next is String) {
            pending[_skippedDueKey] = pending['due_date'];
            pending['due_date'] = next;
          } else if (!_hasSchedule(entry)) {
            // No schedule: the server's next turn has no day.
            pending[_skippedDueKey] = pending['due_date'];
            pending['due_date'] = null;
          }
        }
        return _setAssignmentStatus(entry, choreId, 'skipped');
      case 'undoChore':
        return _unfinish(entry, choreId);
      case 'answerChoreOffer':
        entry['offer'] = null;
        if (payload['request'] case final Map request) {
          final chore = entry['chore'];
          if (chore is Map) _applyChoreEdit(chore, request);
        }
        return true;
      case 'rescheduleChore':
        final due = DateTime.tryParse(payload['dueDate'] as String? ?? '');
        final to = payload['assigneeId'];
        final pending = entry['pending_assignment'];
        if (pending is! Map) return false;
        if (to is String) {
          _handTurn(entry, pending, to, payload['toMe'] == true);
        }
        if (due == null) return to is String;
        final local = due.toLocal();
        pending['due_date'] = local.toIso8601String();
        // Re-derive the bucket so overdue/upcoming badges update offline.
        entry['due_status'] = _deriveDueStatus(local);
        return true;
    }
    return false;
  }

  /// The open turn goes to [to], as the server does it: whoever takes a
  /// housemate's turn has done their own next one, which goes to them.
  static void _handTurn(Map entry, Map pending, String to, bool toMe) {
    final from = pending['user_id'];
    if (from == to) return;
    pending['user_id'] = to;
    if (from is String && from.isNotEmpty) {
      // Handed back, it is simply theirs again.
      final back = pending['handed_from'] == to;
      pending['handed_from'] = back ? null : from;
      pending['handed_reason'] = back ? null : (toMe ? 'taken' : 'given');
      if (entry['next_assignee_user_id'] == to) {
        entry['next_assignee_user_id'] = from;
      }
    }
    pending.remove('away_ends_on');
    entry['assigned_to_me'] = toMe;
  }

  static Map<dynamic, dynamic>? _entryFor(List<dynamic> entries, String id) {
    for (final entry in entries) {
      if (entry is! Map) continue;
      final chore = entry['chore'];
      if (chore is Map && chore['id'] == id) return entry;
    }
    return null;
  }

  static bool _removeChore(List<dynamic> entries, String id) {
    final before = entries.length;
    entries.removeWhere(
        (e) => e is Map && e['chore'] is Map && e['chore']['id'] == id);
    return entries.length != before;
  }

  /// Mirrors the backend's PATCH: every field in the request replaces the
  /// cached one, and description/category are replaced even when absent (the
  /// server clears them), so the offline view matches what will sync.
  static void _applyChoreEdit(Map chore, Map request) {
    const replaced = [
      'name',
      'rotation_type',
      'frequency',
      'period_interval',
      'period_config',
      'start_date',
      'track_date_only',
      'rollover',
      'assignment_type',
      'assignment_config',
      'is_active',
      'supplies',
      'effort',
    ];
    for (final key in replaced) {
      if (request.containsKey(key)) chore[key] = request[key];
    }
    // Empty means cleared, as on the server.
    String? orNull(Object? v) => v is String && v.trim().isNotEmpty ? v : null;
    chore['description'] = orNull(request['description']);
    chore['category'] = orNull(request['category']);
    chore['updated_at'] = DateTime.now().toIso8601String();
  }

  /// The server id of the open turn a cached entry shows, or null for none,
  /// this device's placeholder, or a turn already done or skipped here (the
  /// screen then shows the next person's turn, which the server resolves).
  static String? _serverTurnId(Map? entry) {
    final pending = entry?['pending_assignment'];
    if (pending is! Map) return null;
    final id = pending['id'];
    if (id is! String || id.startsWith(_localAssignmentPrefix)) return null;
    final status = pending['status'];
    if (status is String && status.toLowerCase() != 'pending') return null;
    return id;
  }

  /// Whether the server has moved past the turn a Done or Skip names: it
  /// took the tap although its answer was lost, or a housemate was first. The
  /// turn shown is the next one then, which nobody has touched.
  static bool _turnIsOver(Map entry, Map<String, dynamic> payload) {
    final named = payload['assignmentId'];
    final pending = entry['pending_assignment'];
    final shown = pending is Map ? pending['id'] : null;
    return named is String &&
        shown is String &&
        !shown.startsWith(_localAssignmentPrefix) &&
        shown != named;
  }

  /// Sets the pending assignment's status. A chore the server has not
  /// assigned yet (created offline) gets a placeholder assignment so it
  /// settles out of the queue like any other; undoing removes it again.
  /// The day of the turn a skip passes on: the chore's next occasion after
  /// the skipped turn's day (or now, when that has passed), as the server
  /// counts it. Null for a chore with no schedule.
  static String? _turnAfterSkip(Map entry, Object? skippedDue) {
    final raw = entry['chore'];
    if (raw is! Map) return null;
    try {
      final chore = Chore.fromJson(raw.cast<String, dynamic>());
      final due = skippedDue is String ? DateTime.tryParse(skippedDue) : null;
      return nextChoreDue(DateTime.now(), chore, turnDue: due)
          ?.toUtc()
          .toIso8601String();
    } catch (_) {
      return null;
    }
  }

  static bool _hasSchedule(Map entry) {
    final chore = entry['chore'];
    return chore is Map &&
        const {'hourly', 'daily', 'weekly', 'monthly', 'yearly'}
            .contains(chore['frequency']);
  }

  static bool _setAssignmentStatus(Map entry, String choreId, String status,
      {String? by}) {
    final now = DateTime.now();
    final pending = entry['pending_assignment'];
    if (pending is Map) {
      final id = pending['id'];
      if (status == 'pending' &&
          id is String &&
          id.startsWith(_localAssignmentPrefix)) {
        entry['pending_assignment'] = null;
        return true;
      }
      pending['status'] = status;
      pending['completed_at'] =
          status == 'completed' ? now.toUtc().toIso8601String() : null;
      // Done on this device: the reader did it, whoever's turn it was, or
      // the housemate they named.
      pending['completed_by'] = status == 'completed' ? by ?? '' : null;
      return true;
    }
    if (status == 'pending') return false;
    entry['pending_assignment'] = {
      'id': '$_localAssignmentPrefix$choreId',
      'chore_id': choreId,
      // Unknown until the server assigns it; the chores screen reads an empty
      // doer on a completed placeholder as "you".
      'user_id': '',
      if (by != null) 'completed_by': by,
      'status': status,
      'due_date': null,
      'assigned_at': now.toIso8601String(),
      'completed_at':
          status == 'completed' ? now.toUtc().toIso8601String() : null,
    };
    return true;
  }

  /// Mirrors the server's `due_status` buckets for an optimistic reschedule.
  static String _deriveDueStatus(DateTime dueDate) {
    final days = daysBetween(DateTime.now(), dueDate);
    if (days < 0) return 'overdue';
    if (days == 0) return 'due_today';
    if (days <= 2) return 'due_soon';
    return 'later';
  }

  // ---------------------------------------------------------------------------
  // Subtasks
  // ---------------------------------------------------------------------------

  /// Subtasks are kept per chore in the generic response cache under a key of
  /// their own (not a URL, so the HTTP response cache never collides with it),
  /// with queued edits applied, the same way the current-chores blob is.
  static String _subtasksKey(String choreId) => 'chore_subtasks:$choreId';

  /// The stored subtasks of [choreId], queued edits included.
  Future<List<ChoreSubtask>> getCachedSubtasks(String choreId) async {
    final row = await _db.getResponseCache(_subtasksKey(resolveId(choreId)));
    return _decodeSubtasks(row?.bodyJson);
  }

  /// Fetches the subtasks of [choreId] and returns them with queued edits
  /// applied; offline, returns the stored copy instead of failing.
  Future<List<ChoreSubtask>> loadSubtasks(String choreId) async {
    final id = resolveId(choreId);
    if (!_isLocalId(id)) {
      try {
        // Live only: offline the HTTP response cache would answer with an
        // older body and erase edits that already synced.
        await _refreshSubtasks(id);
      } catch (_) {
        // Offline. Seed from the HTTP response cache only when this chore
        // has no stored copy yet (first open since this cache existed).
        if (await _db.getResponseCache(_subtasksKey(id)) == null) {
          try {
            final asked = _answers.ask();
            await _storeSubtasks(id, await _remote.listSubtasks(id), asked);
          } catch (_) {
            // Warm-up only: the live subtask read shows the list when online.
          }
        }
      }
    }
    return getCachedSubtasks(id);
  }

  Future<void> _refreshSubtasks(String choreId) => _answers.save(
      _subtaskOpTypes,
      () => ResponseCacheInterceptor.liveOnly(
          () => _remote.listSubtasks(choreId)),
      (answer, asked) => _storeSubtasks(choreId, answer, asked));

  Future<void> _storeSubtasks(
          String choreId, List<ChoreSubtask> server, Asked asked) =>
      _db.transaction(() async {
        if (!_answers.takes(_subtasksKey(choreId), asked, answer: server)) {
          return;
        }
        await _writeServerSubtasks(choreId, server);
      });

  Future<void> _writeServerSubtasks(
      String choreId, List<ChoreSubtask> server) async {
    final entries = <dynamic>[for (final s in server) _encodeSubtask(s)];
    final ops = await _pendingOps(_subtaskOpTypes);
    _hideTwins(
      entries,
      _decodeList(
          (await _db.getResponseCache(_subtasksKey(choreId)))?.bodyJson),
      ops.where((op) => op.type == 'createChoreSubtask'),
      nameOf: (p) => p['choreId'] == choreId ? p['title'] as String? : null,
      thing: (e) => e is Map ? e : null,
      nameKey: 'title',
    );
    for (final op in ops) {
      final payload = _decodePayload(op.payloadJson);
      if (payload == null || payload['choreId'] != choreId) continue;
      // Refused, a change waits in the sync sheet; the subtask shows as the
      // server holds it. One added here has no server copy and always shows.
      final subtaskId = payload['subtaskId'] ?? payload['localId'];
      if (!outboxChangeShows(op,
          madeHere: subtaskId is String && _isLocalId(subtaskId))) {
        continue;
      }
      _applySubtaskOp(entries, op.type, payload);
    }
    await _writeSubtasks(choreId, entries);
  }

  /// Adds a subtask locally and queues its create. The returned subtask
  /// carries a `local-` id until the create syncs; later edits made with that
  /// id are retargeted.
  Future<ChoreSubtask> addSubtaskOfflineFirst(
      String choreId, String title) async {
    final localId = 'local-${_uuid.v4()}';
    late final String cid;
    await _db.transaction(() async {
      cid = resolveId(choreId);
      final payload = {'choreId': cid, 'localId': localId, 'title': title};
      await _patchSubtasks(
          cid, (e) => _applySubtaskOp(e, 'createChoreSubtask', payload));
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'createChoreSubtask',
        payload: payload,
        idempotencyKey: 'createChoreSubtask:$localId',
        entityType: 'choreSubtask',
        entityId: localId,
      );
    });
    _afterLocalWrite();
    final now = DateTime.now();
    return ChoreSubtask(
      id: localId,
      choreId: cid,
      title: title,
      createdAt: now,
      updatedAt: now,
    );
  }

  Future<void> toggleSubtaskOfflineFirst(
      String choreId, String subtaskId, bool completed) async {
    final opId = _uuid.v4();
    await _db.transaction(() async {
      final cid = resolveId(choreId);
      final sid = resolveId(subtaskId);
      final payload = {
        'choreId': cid,
        'subtaskId': sid,
        'completed': completed,
      };
      // Each toggle sends the absolute state, so only the newest one queued
      // for this subtask needs to reach the server.
      await _db.deleteOutboxOpsByTypeAndEntity('updateChoreSubtask', sid);
      await _patchSubtasks(
          cid, (e) => _applySubtaskOp(e, 'updateChoreSubtask', payload));
      await _db.enqueueOutbox(
        id: opId,
        type: 'updateChoreSubtask',
        payload: payload,
        idempotencyKey: 'updateChoreSubtask:$opId',
        entityType: 'choreSubtask',
        entityId: sid,
      );
    });
    _afterLocalWrite();
  }

  Future<void> deleteSubtaskOfflineFirst(
      String choreId, String subtaskId) async {
    var queued = false;
    await _db.transaction(() async {
      final cid = resolveId(choreId);
      final sid = resolveId(subtaskId);
      final payload = {'choreId': cid, 'subtaskId': sid};
      await _patchSubtasks(
          cid, (e) => _applySubtaskOp(e, 'deleteChoreSubtask', payload));
      if (_isLocalId(sid)) {
        // The server cannot have it: dropping its queued ops is the delete. A
        // create that went out unanswered stays, and the delete follows it.
        var sent = false;
        for (final create
            in await _db.getOutboxOpsByType('createChoreSubtask')) {
          if (create.entityId == sid &&
              !await dropCreateIfUnsent(_db, create)) {
            sent = true;
          }
        }
        await _db.deleteOutboxOpsByTypeAndEntity('updateChoreSubtask', sid);
        if (!sent) return;
      }
      queued = true;
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'deleteChoreSubtask',
        payload: payload,
        idempotencyKey: 'deleteChoreSubtask:$sid',
        entityType: 'choreSubtask',
        entityId: sid,
      );
    });
    if (!queued) return;
    _afterLocalWrite();
  }

  /// Writes a subtask change the server took into the stored subtasks: a
  /// change a refusal had taken off screen shows again once a Retry lands.
  Future<void> _showLandedSubtaskChange(
      OutboxOp op, Map<String, dynamic> payload, String subtaskId) async {
    final choreId = payload['choreId'];
    if (choreId is! String) return;
    await _patchSubtasks(
        resolveId(choreId),
        (entries) => _applySubtaskOp(
            entries, op.type, {...payload, 'subtaskId': subtaskId}));
  }

  /// Whether a change of the subtask, named [queuedId] in the outbox and
  /// [subtaskId] on the server, is still queued.
  Future<bool> _subtaskChangeQueued(Object? queuedId, String subtaskId) async {
    for (final op in await _pendingOps(
        const ['updateChoreSubtask', 'deleteChoreSubtask'])) {
      final id = _decodePayload(op.payloadJson)?['subtaskId'];
      if (id == subtaskId || id == queuedId) return true;
    }
    return false;
  }

  Future<void> _patchSubtasks(
    String choreId,
    bool Function(List<dynamic> entries) patch,
  ) =>
      _db.transaction(() => _patchStoredSubtasks(choreId, patch));

  Future<void> _patchStoredSubtasks(
    String choreId,
    bool Function(List<dynamic> entries) patch,
  ) async {
    try {
      final row = await _db.getResponseCache(_subtasksKey(choreId));
      List<dynamic> entries;
      try {
        final decoded = row == null ? null : jsonDecode(row.bodyJson);
        entries = decoded is List ? decoded : <dynamic>[];
      } catch (_) {
        entries = <dynamic>[];
      }
      if (!patch(entries)) return;
      await _writeSubtasks(choreId, entries);
    } catch (_) {
      // Best-effort; the next load reconciles.
    }
  }

  Future<void> _writeSubtasks(String choreId, List<dynamic> entries) {
    return _db.upsertResponseCache(
      cacheKey: _subtasksKey(choreId),
      statusCode: 200,
      bodyJson: jsonEncode(entries),
    );
  }

  static bool _applySubtaskOp(
    List<dynamic> entries,
    String type,
    Map<String, dynamic> payload,
  ) {
    switch (type) {
      case 'createChoreSubtask':
        final localId = payload['localId'];
        if (localId is! String) return false;
        if (entries.any((e) => e is Map && e['id'] == localId)) return false;
        var maxPos = -1;
        for (final e in entries) {
          final pos = e is Map ? e['position'] : null;
          if (pos is int && pos > maxPos) maxPos = pos;
        }
        final now = DateTime.now().toIso8601String();
        entries.add({
          'id': localId,
          'chore_id': payload['choreId'],
          'title': payload['title'],
          'completed': false,
          'position': maxPos + 1,
          'created_at': now,
          'updated_at': now,
        });
        return true;
      case 'updateChoreSubtask':
        final id = payload['subtaskId'];
        var changed = false;
        for (final e in entries) {
          if (e is Map && e['id'] == id) {
            e['completed'] = payload['completed'] == true;
            changed = true;
          }
        }
        return changed;
      case 'deleteChoreSubtask':
        final before = entries.length;
        entries.removeWhere((e) => e is Map && e['id'] == payload['subtaskId']);
        return entries.length != before;
    }
    return false;
  }

  static Map<String, dynamic> _encodeSubtask(ChoreSubtask s) => {
        'id': s.id,
        'chore_id': s.choreId,
        'title': s.title,
        'completed': s.completed,
        'position': s.position,
        'created_at': s.createdAt.toIso8601String(),
        'updated_at': s.updatedAt.toIso8601String(),
      };

  static List<ChoreSubtask> _decodeSubtasks(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final subtasks = decoded
          .whereType<Map>()
          .map((m) => ChoreSubtask.fromJson(m.cast<String, dynamic>()))
          .toList()
        ..sort((a, b) => a.position.compareTo(b.position));
      return subtasks;
    } catch (_) {
      return const [];
    }
  }

  // ---------------------------------------------------------------------------
  // Sync
  // ---------------------------------------------------------------------------

  /// Called after a write has queued an op (always after its transaction).
  /// Production passes [_onLocalWrite], which only opens the sync session and
  /// remembers [groupId] for a post-drain refresh; without it (tests, direct
  /// constructions) the op drains and refreshes right away.
  void _afterLocalWrite([String? groupId]) {
    final onLocalWrite = _onLocalWrite;
    if (onLocalWrite == null) {
      unawaited(_drainAndRefresh(groupId));
      return;
    }
    if (groupId != null) _refreshAfterDrain.add(groupId);
    onLocalWrite();
  }

  /// Best-effort immediate sync: push queued ops, then pull server state.
  /// Failures are swallowed; the cache keeps the optimistic patch offline.
  Future<void> _drainAndRefresh(String? groupId) async {
    try {
      await drainOutboxOnce();
      if (groupId != null) await refreshCurrentChores(groupId);
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  /// The id a queued op should be sent with, or null when it must not be
  /// sent now.
  ///
  /// A `local-` id is never sent: the server cannot resolve it. It is either
  /// already mapped (its create synced after this op was read), still waiting
  /// for its create (dead-lettered or later in the pass — the op stays queued
  /// and follows the create), or orphaned because its create was discarded
  /// (the op is dropped; there is nothing on the server to change).
  Future<String?> _targetId(OutboxOp op, String id, String createType) async {
    if (!_isLocalId(id)) return id;
    final mapped = _idRemap[id] ?? _db.syncedIds[id];
    if (mapped != null) return mapped;
    final creates = await _db.getOutboxOpsByType(createType);
    if (creates.any((c) => c.entityId == id)) {
      await holdOutboxOp(_db, op);
      return null;
    }
    await _db.deleteOutboxOp(op.id);
    return null;
  }

  /// Sends a queued write of an existing chore or subtask and clears [op].
  /// A 404 means a housemate deleted it meanwhile: there is nothing left to
  /// change, so the op is done rather than failed (the refresh after the
  /// drain takes the chore off this device). With [staleTurnIsDone], a 409
  /// too: the turn the op named was finished by someone else meanwhile, and
  /// the refresh shows whose turn it is now.
  ///
  /// A Done or Skip refused that way never happened, so the undo queued
  /// after it is dropped too: sent, it would take back the housemate's.
  ///
  /// False when [op] had left the queue by the time it was answered: another
  /// tab sent it too, and what is shown here may be newer than this answer.
  Future<bool> _sendUnlessGone(OutboxOp op, Future<Object?> Function() send,
      {bool staleTurnIsDone = false}) async {
    try {
      await send();
    } catch (e) {
      final response = _responseOf(e);
      final status = response?.statusCode;
      // A 409 with Retry-After is the same request still being processed
      // (the idempotency middleware): try again later.
      final staleTurn = staleTurnIsDone &&
          status == 409 &&
          response?.headers.value('retry-after') == null;
      if (status != 404 && !staleTurn) rethrow;
      if (staleTurn && (op.type == 'completeChore' || op.type == 'skipChore')) {
        await _dropUndoAfter(op);
      }
    }
    final wasQueued = await _db.transaction(() async {
      final queued = await _db.getOutboxOpById(op.id) != null;
      await _db.deleteOutboxOp(op.id);
      return queued;
    });
    // The pass ends with what the server now holds, a change a refusal had
    // taken off screen before a Retry included.
    if (_decodePayload(op.payloadJson)?['groupId'] case final String groupId) {
      _refreshAfterDrain.add(groupId);
    }
    return wasQueued;
  }

  /// Deletes the first undo of [op]'s chore queued after it.
  Future<void> _dropUndoAfter(OutboxOp op) async {
    var after = false;
    for (final queued in await _pendingOps(_choreOpTypes)) {
      if (queued.id == op.id) {
        after = true;
        continue;
      }
      if (!after || queued.entityId != op.entityId) continue;
      if (queued.type == 'undoChore') await _db.deleteOutboxOp(queued.id);
      if (queued.type == 'undoChore' ||
          queued.type == 'completeChore' ||
          queued.type == 'skipChore') {
        return;
      }
    }
  }

  static Response<dynamic>? _responseOf(Object e) {
    final cause = e is ApiException ? e.cause : e;
    return cause is DioException ? cause.response : null;
  }

  /// The drain in progress, if any. See [drainOutboxOnce].
  Future<void>? _draining;

  /// Sends queued chore and subtask ops, one drain at a time.
  ///
  /// Drains are serialised because more than one caller starts them (the
  /// coordinator, a create waiting out its sync window, a test's direct
  /// write). Two overlapping passes would both send the same create, and the
  /// second would then find its op already gone — exactly how a delete made
  /// while the create was in flight looks, so it would delete the chore the
  /// user just made.
  Future<void> drainOutboxOnce() async {
    while (_draining != null) {
      try {
        await _draining;
      } catch (_) {
        // That pass's caller handles its failure; this one starts fresh.
      }
    }
    final pass = _drainPass();
    _draining = pass;
    try {
      await pass;
    } finally {
      if (identical(_draining, pass)) _draining = null;
    }
  }

  Future<void> _drainPass() async {
    await OutboxDrainer(_db).drain(
      // Every chore and subtask op shares this pass deliberately. The drainer
      // re-reads each op fresh inside one createdAt-ordered batch, so
      // rewriting the temp id after a create lands means a completeChore (or
      // a subtask) queued against `local-x` sees the server id when its turn
      // comes. A separate pass would break that ordering.
      types: const [..._choreOpTypes, ..._subtaskOpTypes],
      handlers: {
        'createChore': (op, payload) async {
          final localId = payload['localId'] as String?;
          final rawReq = payload['request'];
          if (localId == null || rawReq is! Map) {
            await _db.deleteOutboxOp(op.id);
            return;
          }
          final Chore created;
          try {
            created = await _remote.createChore(
              CreateChoreRequest.fromJson(rawReq.cast<String, dynamic>()),
              idempotencyKey: op.idempotencyKey,
            );
          } catch (e) {
            if (_awaitingSync.contains(localId) &&
                classifyOutboxError(e) == OutboxErrorDisposition.permanent) {
              _failedCreates[localId] = e;
            }
            rethrow;
          }
          final groupId = payload['groupId'] as String?;
          await _db.transaction(() async {
            _db.noteSyncedId(localId, created.id, also: _idRemap);
            // Gone while the request was out: another tab synced it, or the
            // person signed out. Nothing here is left to change. (A delete
            // made meanwhile is queued behind this op.)
            if (await _db.getOutboxOpById(op.id) == null) return;
            await _db.rewriteOutboxPayloadIds(
                oldId: localId, newId: created.id);
            // Changes made next wait for these in their turn.
            await _db.rewriteOutboxEntityIds(oldId: localId, newId: created.id);
            // Supply lines for this chore now name it (plans/072 threads).
            await ListRepository.adoptLinkTarget(_db,
                oldId: localId, newId: created.id);
            await _db.deleteOutboxOp(op.id);
            if (groupId != null) {
              // Swap the id in place, so a tap between now and the next
              // refresh already targets the server chore. A refresh may have
              // brought the server's own already.
              await _patchCache(groupId, (entries) {
                final entry = _entryFor(entries, localId);
                if (entry == null) return false;
                _removeChore(entries, created.id);
                (entry['chore'] as Map)['id'] = created.id;
                return true;
              });
            }
            await _moveSubtasks(localId, created.id);
          });
          if (_awaitingSync.contains(localId)) {
            _syncedCreates[localId] = created.id;
          }
        },
        'updateChore': (op, payload) async {
          final id =
              await _targetId(op, payload['choreId'] as String, 'createChore');
          final request = payload['request'];
          if (id == null) return;
          if (request is! Map) {
            await _db.deleteOutboxOp(op.id);
            return;
          }
          await _sendUnlessGone(
              op,
              () => _remote.updateChoreBody(id, request.cast<String, dynamic>(),
                  idempotencyKey: op.idempotencyKey));
        },
        'deleteChore': (op, payload) async {
          final id =
              await _targetId(op, payload['choreId'] as String, 'createChore');
          if (id == null) return;
          await _sendUnlessGone(op,
              () => _remote.deleteChore(id, idempotencyKey: op.idempotencyKey));
          // Back on screen if a refusal had put it there before a Retry.
          if (payload['groupId'] case final String groupId) {
            await _patchCache(groupId, (e) => _removeChore(e, id));
          }
        },
        'completeChore': (op, payload) async {
          final id =
              await _targetId(op, payload['choreId'] as String, 'createChore');
          if (id == null) return;
          await _sendUnlessGone(
              op,
              staleTurnIsDone: true,
              () => _remote.completeChore(id,
                  assignmentId: payload['assignmentId'] as String?,
                  doneBy: payload['doneBy'] as String?,
                  // When it was done: the server counts the next turn
                  // from then, however late this goes out.
                  completedAt: op.createdAt,
                  idempotencyKey: op.idempotencyKey));
        },
        'skipChore': (op, payload) async {
          final id =
              await _targetId(op, payload['choreId'] as String, 'createChore');
          if (id == null) return;
          await _sendUnlessGone(
              op,
              staleTurnIsDone: true,
              () => _remote.skipChore(
                    id,
                    skipReason: payload['reason'] as String?,
                    assignmentId: payload['assignmentId'] as String?,
                    // When it was skipped, as for Done.
                    completedAt: op.createdAt,
                    idempotencyKey: op.idempotencyKey,
                  ));
        },
        'rescheduleChore': (op, payload) async {
          final id =
              await _targetId(op, payload['choreId'] as String, 'createChore');
          if (id == null) return;
          await _sendUnlessGone(
              op,
              () => _remote.rescheduleChore(
                    id,
                    dueDate:
                        DateTime.tryParse(payload['dueDate'] as String? ?? ''),
                    assigneeId: payload['assigneeId'] as String?,
                    idempotencyKey: op.idempotencyKey,
                  ));
        },
        'answerChoreOffer': (op, payload) async {
          final id =
              await _targetId(op, payload['choreId'] as String, 'createChore');
          final offer = payload['offer'];
          if (id == null) return;
          if (offer is! Map) {
            await _db.deleteOutboxOp(op.id);
            return;
          }
          await _sendUnlessGone(
              op,
              () => _remote.answerOffer(
                  id, ChoreOffer.fromJson(offer.cast<String, dynamic>()),
                  yes: payload['yes'] == true,
                  idempotencyKey: op.idempotencyKey));
        },
        'undoChore': (op, payload) async {
          final id =
              await _targetId(op, payload['choreId'] as String, 'createChore');
          if (id == null) return;
          // A widget's Done of the chore still queued goes first (the widget
          // queue drains after this one): sent ahead of it, the undo would
          // take back the Done before. It goes once that Done is answered.
          if (await _widgetDoneQueued(id)) return;
          // Naming a turn the chore has moved past answers 409: a
          // housemate finished the next one, which is theirs to keep.
          await _sendUnlessGone(
              op,
              staleTurnIsDone: true,
              () => _remote.undoLastChoreExecution(id,
                  assignmentId: payload['assignmentId'] as String?,
                  idempotencyKey: op.idempotencyKey));
        },
        'createChoreSubtask': (op, payload) async {
          final localId = payload['localId'] as String?;
          final title = payload['title'] as String?;
          if (localId == null || title == null) {
            await _db.deleteOutboxOp(op.id);
            return;
          }
          final choreId =
              await _targetId(op, payload['choreId'] as String, 'createChore');
          if (choreId == null) return;
          final created = await _remote.createSubtask(choreId, title,
              idempotencyKey: op.idempotencyKey);
          await _db.transaction(() async {
            _db.noteSyncedId(localId, created.id, also: _idRemap);
            // As for a chore's create.
            if (await _db.getOutboxOpById(op.id) == null) return;
            await _db.rewriteOutboxPayloadIds(
                oldId: localId, newId: created.id);
            // Changes made next wait for these in their turn.
            await _db.rewriteOutboxEntityIds(oldId: localId, newId: created.id);
            await _db.deleteOutboxOp(op.id);
            await _patchSubtasks(choreId, (entries) {
              if (!entries.any((e) => e is Map && e['id'] == localId)) {
                return false;
              }
              entries.removeWhere((e) => e is Map && e['id'] == created.id);
              for (final e in entries) {
                if (e is Map && e['id'] == localId) e['id'] = created.id;
              }
              return true;
            });
          });
        },
        'updateChoreSubtask': (op, payload) async {
          final id = await _targetId(
              op, payload['subtaskId'] as String, 'createChoreSubtask');
          if (id == null) return;
          final wasQueued = await _sendUnlessGone(
              op,
              () => _remote.updateSubtask(id,
                  completed: payload['completed'] == true,
                  idempotencyKey: op.idempotencyKey));
          if (!wasQueued) return;
          await _db.transaction(() async {
            // A tick queued since goes on showing until it lands itself.
            if (await _subtaskChangeQueued(payload['subtaskId'], id)) return;
            await _showLandedSubtaskChange(op, payload, id);
          });
        },
        'deleteChoreSubtask': (op, payload) async {
          final id = await _targetId(
              op, payload['subtaskId'] as String, 'createChoreSubtask');
          if (id == null) return;
          await _sendUnlessGone(
              op,
              () =>
                  _remote.deleteSubtask(id, idempotencyKey: op.idempotencyKey));
          await _showLandedSubtaskChange(op, payload, id);
        },
      },
      onSecondAnswer: (op) async {
        final payload = _decodePayload(op.payloadJson);
        if (_subtaskOpTypes.contains(op.type)) {
          final choreId = payload?['choreId'];
          if (choreId is String) {
            unawaited(
                _answers.readAgain(() => _refreshSubtasks(resolveId(choreId))));
          }
        } else if (payload?['groupId'] case final String groupId) {
          _refreshAfterDrain.add(groupId);
        }
      },
    );
    final groups = _refreshAfterDrain.toList();
    _refreshAfterDrain.clear();
    for (final groupId in groups) {
      await _answers.readAgain(() => refreshCurrentChores(groupId));
    }
  }

  /// Re-keys the stored subtasks of a chore created offline to its server id,
  /// so subtasks added before the chore synced stay visible under it.
  Future<void> _moveSubtasks(String localChoreId, String serverChoreId) async {
    try {
      final key = _subtasksKey(localChoreId);
      final row = await _db.getResponseCache(key);
      if (row == null) return;
      await _db.upsertResponseCache(
        cacheKey: _subtasksKey(serverChoreId),
        statusCode: row.statusCode,
        bodyJson: row.bodyJson.replaceAll(localChoreId, serverChoreId),
      );
      await (_db.delete(_db.responseCaches)
            ..where((t) => t.cacheKey.equals(key)))
          .go();
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  // ---------------------------------------------------------------------------
  // SSE real-time sync
  // ---------------------------------------------------------------------------

  /// Start receiving real-time updates for [groupId] via SSE.
  ///
  /// On any chore mutation event the local cache is refreshed, which causes
  /// the existing [watchCurrentChores] Drift stream to fire.
  void attachSse(SseService sseService, String groupId) {
    if (_sseService == sseService && _sseGroupId == groupId) return;
    _sseSub?.cancel();
    _sseRefreshes.cancel();
    _sseService = sseService;
    _sseGroupId = groupId;
    // SSE connection is shared with ListRepository; connect is idempotent.
    sseService.connect(groupId);
    _sseSub = sseService.events.listen(_handleSseEvent);
  }

  void detachSse() {
    _sseSub?.cancel();
    _sseSub = null;
    _sseService = null;
    _sseGroupId = null;
    _sseRefreshes.cancel();
  }

  void _handleSseEvent(SseEvent event) {
    if (_sseGroupId == null || event.groupId != _sseGroupId) return;
    switch (event.type) {
      case 'chore:created':
      case 'chore:updated':
      case 'chore:deleted':
      case 'chore:rotated':
      case 'chore:completed':
      case 'chore:skipped':
      case 'chore:rescheduled':
      case SseEvent.resyncType:
        _sseRefreshes.schedule(event.groupId);
    }
  }

  static List<dynamic> _decodeList(String? raw) {
    try {
      final decoded = raw == null || raw.isEmpty ? null : jsonDecode(raw);
      return decoded is List ? decoded : const [];
    } catch (_) {
      return const [];
    }
  }

  static Map<String, dynamic>? _decodePayload(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? decoded.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    }
  }

  List<CurrentChore> _decode(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => CurrentChore.fromJson(m.cast<String, dynamic>()))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Map<String, dynamic> _encodeCurrentChore(CurrentChore c) => {
        'chore': c.chore.toJson(),
        'pending_assignment': c.pendingAssignment == null
            ? null
            : {
                'id': c.pendingAssignment!.id,
                'chore_id': c.pendingAssignment!.choreId,
                'user_id': c.pendingAssignment!.userId,
                'status': c.pendingAssignment!.status,
                'due_date': _utc(c.pendingAssignment!.dueDate),
                'assigned_at': _utc(c.pendingAssignment!.assignedAt),
                'completed_at': _utc(c.pendingAssignment!.completedAt),
                ...c.pendingAssignment!.handoffJson(),
              },
        'last_assignment': c.lastAssignment == null
            ? null
            : {
                'id': c.lastAssignment!.id,
                'chore_id': c.lastAssignment!.choreId,
                'user_id': c.lastAssignment!.userId,
                'status': c.lastAssignment!.status,
                'due_date': _utc(c.lastAssignment!.dueDate),
                'assigned_at': _utc(c.lastAssignment!.assignedAt),
                'completed_at': _utc(c.lastAssignment!.completedAt),
                if (c.lastAssignment!.completedBy case final by?)
                  'completed_by': by,
              },
        'due_status': c.dueStatus,
        'assigned_to_me': c.assignedToMe,
        'next_assignee_user_id': c.nextAssigneeUserId,
        if (c.marks case final marks?)
          'marks': [
            for (final m in marks)
              {'by': m.by, 'on': m.on.toIso8601String().substring(0, 10)},
          ],
        if (c.offer case final offer?) 'offer': offer.toJson(),
      };

  /// An instant as UTC with its offset, so the cache reads back the same
  /// moment even after the device's time zone changes.
  static String? _utc(DateTime? t) => t?.toUtc().toIso8601String();
}
