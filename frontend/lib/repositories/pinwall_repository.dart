import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:uuid/uuid.dart';

import '../models/pinwall_models.dart';
import '../services/pinwall_service.dart';
import '../services/response_cache_interceptor.dart';
import '../services/sse_service.dart';
import '../storage/app_database.dart';
import '../theme/colors.dart';
import '../utils/coalesced_refresh.dart';
import '../utils/note_seed.dart';
import 'outbox_drainer.dart';
import 'server_answers.dart';

/// A note moved on another phone, and by whom.
typedef PinwallNoteMove = ({String groupId, String postId, String userId});

class PinwallRepository {
  final AppDatabase _db;
  final PinwallService _remote;
  final Uuid _uuid;

  /// Production hook for the sync session: told when a write queued an op,
  /// instead of draining right away. See [noteLocalWrite].
  final void Function()? _onLocalWrite;

  /// The id a note's linked [type] ('list', 'chore', 'expense') has now:
  /// the server id when [id] is a temp id whose create has synced.
  final Future<String> Function(String type, String id)? _resolveLinkedId;
  late final _answers = ServerAnswers(_db);

  /// The cached board of [groupId], by which its answers are ordered; Home's
  /// aggregate fills it too.
  static String answerKey(String groupId) => 'pinwall:$groupId';

  /// Board reads on their way.
  int _refreshing = 0;

  /// The drain pass in flight, which [syncPostNow] joins.
  Future<void>? _draining;

  /// Temp id → server id for notes whose create synced this session, so a
  /// photo still uploading for a temp note finds the note's server row.
  final Map<String, String> _syncedIds = {};

  SseService? _sseService;
  StreamSubscription<SseEvent>? _sseSub;
  String? _sseGroupId;

  /// Post events carry only an id, so each one means a refetch of the board.
  /// A burst of them (a housemate dragging notes around) costs one fetch.
  late final _sseRefreshes =
      CoalescedRefresh<String>((groupId) => refreshPosts(groupId));

  PinwallRepository({
    required AppDatabase db,
    required PinwallService remote,
    Uuid? uuid,
    void Function()? onLocalWrite,
    Future<String> Function(String type, String id)? resolveLinkedId,
  })  : _db = db,
        _remote = remote,
        _uuid = uuid ?? const Uuid(),
        _onLocalWrite = onLocalWrite,
        _resolveLinkedId = resolveLinkedId;

  /// Subscribe to the group's SSE stream so a flatmate pinning or removing a
  /// note repaints every open board. Events carry only an id; we reconcile
  /// against the server (refetch on create) or the cache (remove on delete),
  /// which fires the existing [watchPosts] Drift stream.
  void attachSse(SseService sseService, String groupId) {
    if (_sseService == sseService && _sseGroupId == groupId) return;
    _sseSub?.cancel();
    _sseRefreshes.cancel();
    _sseService = sseService;
    _sseGroupId = groupId;
    sseService.connect(groupId);
    _sseSub = sseService.events.listen(_handleSseEvent);
  }

  /// Stop the active SSE subscription without closing the shared service.
  void detachSse() {
    _sseSub?.cancel();
    _sseSub = null;
    _sseService = null;
    _sseGroupId = null;
    _sseRefreshes.cancel();
  }

  final _moves = StreamController<PinwallNoteMove>.broadcast();

  /// Notes moved on another phone, with who moved them when the server says
  /// (a newer one sends `user_id` with each move): an open board names them
  /// as the note glides to its new place once the refetch brings it (plan
  /// 072). Nothing is said without it.
  Stream<PinwallNoteMove> get noteMoves => _moves.stream;

  Future<void> _handleSseEvent(SseEvent event) async {
    if (_sseGroupId == null || event.groupId != _sseGroupId) return;
    if (event.type == 'pinwall:post_moved') {
      final postId = event.payload['post_id'];
      final userId = event.payload['user_id'];
      if (postId is String && userId is String && userId.isNotEmpty) {
        _moves.add((groupId: event.groupId, postId: postId, userId: userId));
      }
    }
    switch (event.type) {
      case 'pinwall:post_created':
      case 'pinwall:post_moved':
      case 'pinwall:post_updated':
      case SseEvent.resyncType:
        // The event body is untrusted, so refetch the canonical list — this
        // also carries the new positions so open boards reconcile a move.
        _sseRefreshes.schedule(event.groupId);
      case 'expense:deleted':
      case 'chore:deleted':
      case 'list:deleted':
        // A note's link lasts as long as what it points at: the server
        // stops showing it from then on, and says nothing about the note.
        for (final key in const ['expense_id', 'chore_id', 'list_id']) {
          if (event.payload[key] case final String id) {
            await _dropCachedLinksTo(event.groupId, id);
          }
        }
      case 'pinwall:post_deleted':
        final id = event.payload['post_id'] as String?;
        if (id != null) {
          await _removeCachedPost(event.groupId, id);
          // A read of the board on its way may still have the note.
          if (_refreshing > 0) {
            _answers.overtake(answerKey(event.groupId));
            _sseRefreshes.schedule(event.groupId);
          }
        }
    }
  }

  Stream<List<PinwallPost>> watchPosts(String groupId) {
    return _db.watchPinwallPosts(groupId).map((row) => _decode(row?.postsJson));
  }

  Future<List<PinwallPost>> getPostsOnce(String groupId) async {
    final row = await _db.getPinwallPostsOnce(groupId);
    return _decode(row?.postsJson);
  }

  /// Returns a recently refreshed cache entry, or null when the caller should
  /// contact the server. Home uses this to share its aggregate response with
  /// the pinwall provider without immediately issuing the old duplicate GET.
  Future<List<PinwallPost>?> getFreshPosts(
    String groupId, {
    Duration maxAge = const Duration(seconds: 30),
  }) async {
    final row = await _db.getPinwallPostsOnce(groupId);
    // Either way: a copy saved while the clock ran ahead is not a fresh one.
    if (row == null ||
        DateTime.now().difference(row.updatedAt).abs() > maxAge) {
      return null;
    }
    return _decode(row.postsJson);
  }

  /// Notes asked for per request: the most the server sends in one page.
  static const pageSize = 500;

  /// The most pages one refresh reads, so a runaway board cannot loop.
  static const maxPages = 40;

  /// Replaces the cached post list for [groupId] with the server's whole
  /// board, read page by page: the cache is one shared blob, so a refresh
  /// that read only the newest notes would drop every older one from it.
  Future<void> refreshPosts(String groupId) {
    final running = _answers.refresh((asked) => _refreshPosts(groupId, asked));
    _underWay[groupId] = running;
    running.whenComplete(() {
      if (identical(_underWay[groupId], running)) _underWay.remove(groupId);
    }).ignore();
    return running;
  }

  final Map<String, Future<void>> _underWay = {};

  /// Done once a refresh of [groupId]'s notes that is on its way is.
  Future<void> refreshUnderWay(String groupId) async =>
      _underWay[groupId]?.catchError((Object _) {});

  Future<void> _refreshPosts(String groupId, Asked asked) async {
    // Live only (the service also marks the request): a stale offline body
    // would roll the board back. Offline the refresh fails and the cache
    // stands.
    _refreshing++;
    final List<PinwallPost> posts;
    try {
      posts = await ResponseCacheInterceptor.liveOnly(
          () => _listWholeBoard(groupId));
    } finally {
      _refreshing--;
    }
    await _db.transaction(() async {
      if (!_answers.takes(answerKey(groupId), asked, answer: posts)) return;
      final entries = await withPendingWrites(
        _db,
        groupId,
        keepTouched(
          [for (final p in posts) p.toJson()],
          _decodeEntries((await _db.getPinwallPostsOnce(groupId))?.postsJson),
          {
            for (final op in _answers.answeredWhile(asked, opTypes))
              if (op.entityId case final id?) resolveId(id),
          },
          (e) => e['id'] as String?,
          newestFirst: true,
        ),
      );
      await _db.upsertPinwallPosts(
        groupId: groupId,
        postsJson: jsonEncode(entries),
      );
    });
  }

  /// Every note of [groupId], newest first. A page shorter than [pageSize]
  /// is the last; a page with nothing new (a server that ignores offset)
  /// ends the read too. A note that moved between pages is kept once.
  Future<List<PinwallPost>> _listWholeBoard(String groupId) async {
    final seen = <String>{};
    final posts = <PinwallPost>[];
    for (var page = 0; page < maxPages; page++) {
      final batch = await _remote.listPosts(groupId,
          limit: pageSize, offset: page * pageSize);
      var added = 0;
      for (final post in batch) {
        if (seen.add(post.id)) {
          posts.add(post);
          added++;
        }
      }
      if (batch.length < pageSize || added == 0) break;
    }
    return posts;
  }

  /// Lays a server's newest notes ([newest], newest first, as Home's
  /// aggregate sends them) over the cached board without dropping the older
  /// notes the aggregate leaves out. [complete] says [newest] is the whole
  /// board (fewer notes than the aggregate's limit), so the cache becomes
  /// exactly it. Otherwise a cached note older than every note in [newest]
  /// stays; a newer one missing from it was deleted.
  static List<Map<String, dynamic>> mergeNewestPosts(
    List<Map<String, dynamic>> cached,
    List<Map<String, dynamic>> newest, {
    required bool complete,
  }) {
    if (complete || newest.isEmpty) return newest;
    DateTime? createdAt(Map<String, dynamic> e) =>
        DateTime.tryParse(e['created_at'] as String? ?? '');
    final oldest = newest
        .map(createdAt)
        .whereType<DateTime>()
        .fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
    if (oldest == null) return newest;
    final ids = {for (final e in newest) e['id']};
    return [
      ...newest,
      for (final e in cached)
        if (!ids.contains(e['id']) && (createdAt(e)?.isBefore(oldest) ?? false))
          e,
    ];
  }

  /// Every op type this repository queues, in no particular order.
  static const opTypes = [
    _createOp,
    _deleteOp,
    _updateOp,
    _positionOp,
  ];
  static const _createOp = 'createPinwallPost';
  static const _deleteOp = 'deletePinwallPost';

  /// The op that creates each kind of thing a note can link to.
  static const _linkedCreateOps = {
    'list': 'createList',
    'chore': 'createChore',
    'expense': 'createExpense',
  };
  static const _updateOp = 'updatePinwallPost';
  static const _positionOp = 'updatePinwallPostPosition';

  /// Re-applies still-queued pinwall writes onto a server snapshot of
  /// [groupId]'s posts, in the order they were made.
  ///
  /// The cache is one JSON blob, so every refresh (this repository's, the
  /// Home aggregate's, an SSE nudge from a flatmate) is a wholesale
  /// overwrite. Without this, a refresh that lands before the drain would
  /// erase a note pinned offline, resurrect one deleted offline and undo
  /// offline edits and moves, until the outbox finally caught up. Each step
  /// sets an absolute value, so running it over a cache that already shows
  /// the writes is a no-op; an op stops being re-applied exactly when it
  /// syncs and leaves the outbox.
  static Future<List<Map<String, dynamic>>> withPendingWrites(
    AppDatabase db,
    String groupId,
    List<Map<String, dynamic>> serverEntries,
  ) async {
    final ops = await db.getOutboxOpsByTypes(opTypes);
    final queuedCreates = {
      for (final op in ops)
        if (op.type == _createOp && op.entityId != null) op.entityId!,
    };

    // A temp post whose create is gone (it was discarded after failing) is a
    // ghost the server will never have: drop it rather than keep it forever.
    final entries = [
      for (final e in serverEntries)
        if (!(e['id'] is String &&
            _isLocalId(e['id'] as String) &&
            !queuedCreates.contains(e['id'])))
          e,
    ];
    if (ops.isEmpty) return entries;
    // A create whose answer was lost: the server may list the note already,
    // beside the one shown here. It is one note, so it waits for the answer.
    final unanswered = [
      for (final op in ops)
        if (op.type == _createOp && outboxOpMayHaveLanded(op)) op,
    ];
    if (unanswered.isNotEmpty) {
      final known = {
        for (final e in _decodeEntries(
            (await db.getPinwallPostsOnce(groupId))?.postsJson))
          e['id'],
      };
      for (final op in unanswered) {
        final Object? payload = jsonDecode(op.payloadJson);
        if (payload is! Map || payload['groupId'] != groupId) continue;
        final twin = entries.indexWhere((e) =>
            !known.contains(e['id']) &&
            !_isLocalId(e['id'] as String? ?? '') &&
            e['user_id'] == payload['userId'] &&
            e['content'] == payload['content']);
        if (twin >= 0) entries.removeAt(twin);
      }
    }
    void patch(String? postId, void Function(Map<String, dynamic> e) apply) {
      if (postId == null) return;
      for (final e in entries) {
        if (e['id'] == postId) apply(e);
      }
    }

    for (final op in ops) {
      final Map<String, dynamic> payload;
      try {
        payload = (jsonDecode(op.payloadJson) as Map).cast<String, dynamic>();
      } catch (_) {
        continue; // A malformed op is the drainer's problem, not the cache's.
      }
      if (payload['groupId'] != groupId) continue;
      final postId = payload['postId'] as String?;
      // Refused, a change waits in the sync sheet; the note shows as the
      // server holds it.
      if (op.type != _createOp &&
          !outboxChangeShows(op, madeHere: _isLocalId(postId ?? ''))) {
        continue;
      }
      switch (op.type) {
        case _createOp:
          final tempId = payload['tempId'] as String?;
          if (tempId == null || entries.any((e) => e['id'] == tempId)) {
            continue;
          }
          entries.insert(0, _pendingPost(op, payload, tempId).toJson());
        case _deleteOp:
          entries.removeWhere((e) => e['id'] == postId);
        case _updateOp:
          patch(postId, (e) {
            e['content'] = payload['content'];
            _setOrClear(e, 'color', payload['color'] as String?);
            _setOrClear(e, 'size', payload['size'] as String?);
            _applyReminder(e, _reminderOf(payload));
          });
        case _positionOp:
          patch(postId, (e) {
            e['pos_x'] = payload['x'];
            e['pos_y'] = payload['y'];
          });
      }
    }
    return entries;
  }

  /// The synthetic post a queued create stands for. Ops queued by older
  /// builds carry neither author nor timestamp; the op's own time is the
  /// closest truth, and an empty author renders as "someone".
  static PinwallPost _pendingPost(
    OutboxOp op,
    Map<String, dynamic> payload,
    String tempId,
  ) {
    final remindRaw = payload['remindAt'] as String?;
    final createdRaw = payload['createdAt'] as String?;
    return PinwallPost(
      id: tempId,
      groupId: payload['groupId'] as String,
      userId: payload['userId'] as String? ?? '',
      content: payload['content'] as String? ?? '',
      createdAt: (createdRaw == null ? null : DateTime.tryParse(createdRaw)) ??
          op.createdAt,
      remindAt: remindRaw == null ? null : DateTime.tryParse(remindRaw),
      color: payload['color'] as String?,
      linkedEntityType: payload['linkedEntityType'] as String?,
      linkedEntityId: payload['linkedEntityId'] as String?,
    );
  }

  static void _setOrClear(Map<String, dynamic> e, String key, String? value) {
    if (value == null || value.isEmpty) {
      e.remove(key);
    } else {
      e[key] = value;
    }
  }

  /// Queues a post creation and inserts a synthetic "pending" post into the
  /// cache so it appears immediately offline. Text, reminder and a linked
  /// chore/list/expense all queue; media attachments require the network and
  /// are handled by the online path. When the create syncs, the temp post is
  /// swapped for the server's row and every op queued against the temp id
  /// (edits, moves) is retargeted at the server id. A linked entity that was
  /// itself created offline is retargeted the same way when it syncs first
  /// (the coordinator drains lists, money and chores before the pinwall).
  /// Returns the temporary local id.
  Future<String> createPostOfflineFirst(
    String groupId, {
    required String content,
    required String userId,
    DateTime? remindAt,
    String? linkedEntityType,
    String? linkedEntityId,
  }) async {
    final tempId = 'local-${_uuid.v4()}';
    // Picked here and sent: picked from the id, it changed as the note synced.
    final colors = MitlistColors.notePaletteByName.keys;
    final color = colors.elementAt(noteSeed(tempId) % colors.length);
    final createdAt = DateTime.now();
    final hasLink = linkedEntityType != null &&
        linkedEntityId != null &&
        linkedEntityId.isNotEmpty;
    await _db.transaction(() async {
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: _createOp,
        payload: {
          'groupId': groupId,
          'content': content,
          'tempId': tempId,
          'userId': userId,
          'createdAt': createdAt.toUtc().toIso8601String(),
          'color': color,
          if (remindAt != null) 'remindAt': remindAt.toUtc().toIso8601String(),
          if (hasLink) 'linkedEntityType': linkedEntityType,
          if (hasLink) 'linkedEntityId': linkedEntityId,
        },
        idempotencyKey: '$_createOp:$groupId:$tempId',
        entityType: 'pinwallPost',
        entityId: tempId,
      );
      await _insertCachedPost(PinwallPost(
        id: tempId,
        groupId: groupId,
        userId: userId,
        content: content,
        createdAt: createdAt,
        remindAt: remindAt,
        color: color,
        linkedEntityType: hasLink ? linkedEntityType : null,
        linkedEntityId: hasLink ? linkedEntityId : null,
      ));
    });
    return tempId;
  }

  /// Removes a note now and queues the server delete.
  ///
  /// A note the server cannot have has nothing to delete there: its queued
  /// create, edits and moves are simply dropped, so a note pinned and
  /// unpinned on a plane never touches the network. A create that went out
  /// unanswered may have landed, so it stays and the delete follows it under
  /// the temp id. Edits and moves still queued are dropped either way; they
  /// would only be sent to a note that is about to be gone.
  Future<void> deletePostOfflineFirst(
      String groupId, String requestedId) async {
    await _db.transaction(() async {
      final postId = resolveId(requestedId);
      await _db.deleteOutboxOpsByTypeAndEntity(_updateOp, postId);
      await _db.deleteOutboxOpsByTypeAndEntity(_positionOp, postId);
      final create = _isLocalId(postId) ? await _queuedCreate(postId) : null;
      if (!_isLocalId(postId) ||
          (create != null && !await dropCreateIfUnsent(_db, create))) {
        await _db.enqueueOutbox(
          id: _uuid.v4(),
          type: _deleteOp,
          payload: {'groupId': groupId, 'postId': postId},
          idempotencyKey: '$_deleteOp:$postId',
          entityType: 'pinwallPost',
          entityId: postId,
        );
      }
      // Optimistic removal so the note disappears immediately offline.
      await _removeCachedPost(groupId, postId);
    });
  }

  static bool _isLocalId(String id) => id.startsWith('local-');

  Future<OutboxOp?> _queuedCreate(String postId) async {
    for (final create in await _db.getOutboxOpsByType(_createOp)) {
      if (create.entityId == postId) return create;
    }
    return null;
  }

  /// The server id [id] ended up with if it was a temp id that has synced,
  /// otherwise [id] itself.
  String resolveId(String id) => _syncedIds[id] ?? _db.syncedIds[id] ?? id;

  /// Sends [postId]'s queued create now and returns the note's server id, or
  /// null while the note is still only on this device. For a photo, which
  /// can only be attached to a note the server has.
  Future<String?> syncPostNow(String postId) async {
    // A pass already running may have read its batch before this note was
    // queued, so a second pass picks it up.
    for (var pass = 0; pass < 2 && _isLocalId(resolveId(postId)); pass++) {
      await drainOutboxOnce();
    }
    final id = resolveId(postId);
    return _isLocalId(id) ? null : id;
  }

  /// Whether [postId]'s create is still queued and may yet go out: it has
  /// not synced and has not failed for good.
  Future<bool> waitsToSync(String postId) async {
    final create = await _queuedCreate(resolveId(postId));
    return create != null && !outboxOpFailedForGood(create);
  }

  /// Persists a note's placement on the shared cork board. Patches the cached
  /// blob so the move sticks immediately/offline, then queues the server sync
  /// (which broadcasts to other members via SSE). A move of a note that is
  /// still waiting for its create queues against the temp id and is
  /// retargeted at the server id when the create syncs.
  Future<void> updatePostPositionOfflineFirst(
    String groupId,
    String requestedId,
    double x,
    double y,
  ) async {
    await _db.transaction(() async {
      final postId = resolveId(requestedId);
      await _patchCachedPostPosition(groupId, postId, x, y);
      // Positions are last-write-wins, so only the newest queued move for this
      // note needs to reach the server.
      await _db.deleteOutboxOpsByTypeAndEntity(
          'updatePinwallPostPosition', postId);
      // The idempotency key must be unique per *move*, not per post: the
      // server remembers a key together with its body hash for 7 days and
      // answers a reused key with a different x/y with a plain 409.
      final opId = _uuid.v4();
      await _db.enqueueOutbox(
        id: opId,
        type: 'updatePinwallPostPosition',
        payload: {'groupId': groupId, 'postId': postId, 'x': x, 'y': y},
        idempotencyKey: 'updatePinwallPostPosition:$postId:$opId',
        entityType: 'pinwallPost',
        entityId: postId,
      );
    });
  }

  /// Edits a note's content and presentation (color/size). Patches the cached
  /// blob so the edit shows immediately/offline, then queues the server sync
  /// (which broadcasts pinwall:post_updated via SSE). Callers pass the full
  /// desired state — content plus color/size ('' clears a choice) — so a
  /// newer queued edit for the same note can simply replace an older one.
  /// Edits to a note still waiting for its create queue against the temp id
  /// and are retargeted at the server id when the create syncs, like moves.
  Future<void> updatePostOfflineFirst(
    String groupId,
    String requestedId, {
    required String content,
    required String color,
    required String size,
    PinwallReminderEdit? reminder,
  }) async {
    await _db.transaction(() async {
      final postId = resolveId(requestedId);
      await _patchCachedPost(groupId, postId, (e) {
        _applyReminder(e, reminder);
        e['content'] = content;
        if (color.isEmpty) {
          e.remove('color');
        } else {
          e['color'] = color;
        }
        if (size.isEmpty) {
          e.remove('size');
        } else {
          e['size'] = size;
        }
      });
      // The edit sheet always submits the complete state, so only the newest
      // queued edit for this note needs to reach the server.
      await _db.deleteOutboxOpsByTypeAndEntity('updatePinwallPost', postId);
      // Unique per *edit*, not per post: the server remembers a key with its
      // body hash for 7 days and answers a reused key with a new body as 409.
      final opId = _uuid.v4();
      await _db.enqueueOutbox(
        id: opId,
        type: 'updatePinwallPost',
        payload: {
          'groupId': groupId,
          'postId': postId,
          'content': content,
          'color': color,
          'size': size,
          if (reminder != null)
            'reminder': {'at': reminder.at?.toUtc().toIso8601String()},
        },
        idempotencyKey: 'updatePinwallPost:$postId:$opId',
        entityType: 'pinwallPost',
        entityId: postId,
      );
    });
  }

  /// A queued edit's reminder: none when the edit left it alone (an editor
  /// on a server that does not take it, or an op queued before the field).
  static PinwallReminderEdit? _reminderOf(Map<String, dynamic> payload) {
    final reminder = payload['reminder'];
    if (reminder is! Map) return null;
    final at = reminder['at'];
    return (at: at is String ? DateTime.tryParse(at) : null);
  }

  /// Lays an edit's reminder on a cached note the way the server does: a new
  /// time, or a clear, forgets the earlier delivery, so a reminder that went
  /// out shows as to come again; the same time keeps it as it was.
  static void _applyReminder(
    Map<dynamic, dynamic> entry,
    PinwallReminderEdit? reminder,
  ) {
    if (reminder == null) return;
    final at = reminder.at;
    final current = DateTime.tryParse(entry['remind_at'] as String? ?? '');
    final same = at == null || current == null
        ? at == current
        : at.isAtSameMomentAs(current);
    if (same) return;
    entry['remind_at'] = at?.toUtc().toIso8601String();
    entry.remove('reminder_sent_at');
  }

  /// Applies [patch] to the cached JSON entry for [postId], best-effort.
  Future<void> _patchCachedPost(
    String groupId,
    String postId,
    void Function(Map<dynamic, dynamic> entry) patch,
  ) =>
      _db.transaction(() => _patchCachedEntry(groupId, postId, patch));

  Future<void> _patchCachedEntry(
    String groupId,
    String postId,
    void Function(Map<dynamic, dynamic> entry) patch,
  ) async {
    final row = await _db.getPinwallPostsOnce(groupId);
    final raw = row?.postsJson;
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      var changed = false;
      for (final e in decoded) {
        if (e is Map && e['id'] == postId) {
          patch(e);
          changed = true;
          break;
        }
      }
      if (!changed) return;
      await _db.upsertPinwallPosts(
        groupId: groupId,
        postsJson: jsonEncode(decoded),
      );
    } catch (_) {
      // Best-effort; a later refresh reconciles from the server.
    }
  }

  Future<void> _patchCachedPostPosition(
      String groupId, String postId, double x, double y) {
    return _patchCachedPost(groupId, postId, (e) {
      e['pos_x'] = x;
      e['pos_y'] = y;
    });
  }

  /// Prepends [post] to the cached posts blob (most-recent-first).
  Future<void> _insertCachedPost(PinwallPost post) async {
    final row = await _db.getPinwallPostsOnce(post.groupId);
    final raw = row?.postsJson;
    List<dynamic> list;
    if (raw == null || raw.isEmpty) {
      list = [];
    } else {
      final decoded = jsonDecode(raw);
      list = decoded is List ? decoded : [];
    }
    list.insert(0, post.toJson());
    await _db.upsertPinwallPosts(
      groupId: post.groupId,
      postsJson: jsonEncode(list),
    );
  }

  /// Takes the link to [entityId], something made offline whose create was
  /// discarded, off the notes waiting to be created with it: it will never
  /// exist. Each note keeps the person's words and goes out unlinked,
  /// re-armed if it had failed for good waiting on that create.
  Future<void> dropLinksTo(String entityId) async {
    await _db.transaction(() async {
      for (final op in await _db.getOutboxOpsByType(_createOp)) {
        final payload = jsonDecode(op.payloadJson);
        if (payload is! Map || payload['linkedEntityId'] != entityId) continue;
        payload
          ..remove('linkedEntityType')
          ..remove('linkedEntityId');
        await (_db.update(_db.outboxOps)..where((t) => t.id.equals(op.id)))
            .write(OutboxOpsCompanion(payloadJson: Value(jsonEncode(payload))));
        if (outboxOpFailedForGood(op)) {
          await _db.resetFailedOutboxOps(id: op.id);
        }
        if ((payload['groupId'], payload['tempId'])
            case (final String groupId, final String tempId)) {
          await _patchCachedPost(groupId, tempId, (e) {
            e
              ..remove('linked_entity_type')
              ..remove('linked_entity_id');
          });
        }
      }
    });
  }

  /// The notes kept for [groupId] no longer link to [entityId], which a
  /// housemate deleted.
  Future<void> _dropCachedLinksTo(String groupId, String entityId) async {
    var changed = false;
    await _db.transaction(() async {
      final raw = (await _db.getPinwallPostsOnce(groupId))?.postsJson;
      if (raw == null || raw.isEmpty) return;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! List) return;
        for (final e in decoded) {
          if (e is Map && e['linked_entity_id'] == entityId) {
            e
              ..remove('linked_entity_type')
              ..remove('linked_entity_id');
            changed = true;
          }
        }
        if (changed) {
          await _db.upsertPinwallPosts(
              groupId: groupId, postsJson: jsonEncode(decoded));
        }
      } catch (_) {
        // A kept copy that no longer reads is replaced by the next read.
      }
    });
    // A read of the board on its way may still have the link.
    if (changed && _refreshing > 0) {
      _answers.overtake(answerKey(groupId));
      _sseRefreshes.schedule(groupId);
    }
  }

  Future<void> _removeCachedPost(String groupId, String postId) =>
      _db.transaction(() => _removeCachedEntry(groupId, postId));

  Future<void> _removeCachedEntry(String groupId, String postId) async {
    final row = await _db.getPinwallPostsOnce(groupId);
    final raw = row?.postsJson;
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      decoded.removeWhere((e) => e is Map && e['id'] == postId);
      await _db.upsertPinwallPosts(
        groupId: groupId,
        postsJson: jsonEncode(decoded),
      );
    } catch (_) {
      // Best-effort; the drain + refresh reconciles.
    }
  }

  /// Tells the sync session that a pinwall write queued an op. The board,
  /// composer and editor call this after an `*OfflineFirst` write (the writes
  /// themselves stay side-effect free so callers pick the moment). Production
  /// passes [_onLocalWrite], which only opens the session; without it (tests,
  /// direct constructions) the op drains right away.
  void noteLocalWrite() {
    final onLocalWrite = _onLocalWrite;
    if (onLocalWrite != null) {
      onLocalWrite();
    } else {
      // The write stays in the outbox and is retried.
      unawaited(drainOutboxOnce().catchError((_) {}));
    }
  }

  /// Runs one drain pass, or joins the one already running: of two passes
  /// sending one note's create, the second would take the note for
  /// discarded and delete it.
  Future<void> drainOutboxOnce() =>
      _draining ??= _drainPass().whenComplete(() => _draining = null);

  Future<void> _drainPass() async {
    await OutboxDrainer(_db).drain(
      types: opTypes,
      handlers: {
        _createOp: (op, payload) async {
          final groupId = payload['groupId'] as String;
          final tempId = payload['tempId'] as String?;
          final remindRaw = payload['remindAt'] as String?;
          final linkedType = payload['linkedEntityType'] as String?;
          var linkedId = payload['linkedEntityId'] as String?;
          if (linkedType != null && linkedId != null) {
            // Picked before the thing synced: its create's sync rewrote the
            // ops queued then, not this one.
            linkedId =
                await _resolveLinkedId?.call(linkedType, linkedId) ?? linkedId;
            // Not on the server yet: a temp id would be dropped or kept dead.
            final linkedCreate = _linkedCreateOps[linkedType];
            if (linkedCreate != null &&
                await waitsForQueuedCreate(_db, op,
                    createType: linkedCreate, entityId: linkedId)) {
              return;
            }
          }
          final created = await _remote.createPost(
            groupId,
            content: payload['content'] as String,
            remindAt: remindRaw != null ? DateTime.parse(remindRaw) : null,
            linkedEntityType: linkedType,
            linkedEntityId: linkedId,
            color: payload['color'] as String?,
            idempotencyKey: op.idempotencyKey,
          );
          await _onCreateSynced(op, groupId, tempId, created);
          // Best-effort: the cache already holds the server's row.
          await refreshPosts(groupId).catchError((_) {});
        },
        _deleteOp: (op, payload) async {
          if (await _waitsForCreate(op, payload)) return;
          final groupId = payload['groupId'] as String;
          try {
            await _remote.deletePost(
              groupId,
              payload['postId'] as String,
              idempotencyKey: op.idempotencyKey,
            );
          } on DioException catch (e) {
            // Already gone (a flatmate deleted it first): the goal is met.
            if (e.response?.statusCode != 404) rethrow;
          }
          await _db.deleteOutboxOp(op.id);
          // The delete is done; this refresh only updates the cache.
          await refreshPosts(groupId).catchError((_) {});
        },
        _updateOp: (op, payload) async {
          if (await _waitsForCreate(op, payload)) return;
          // The cache already holds the edited note; no refetch needed on the
          // origin device. Other members reconcile via pinwall:post_updated.
          try {
            await _remote.updatePost(
              payload['groupId'] as String,
              payload['postId'] as String,
              content: payload['content'] as String,
              color: payload['color'] as String? ?? '',
              size: payload['size'] as String? ?? '',
              reminder: _reminderOf(payload),
              idempotencyKey: op.idempotencyKey,
            );
            // Back on screen if a refusal had taken it off before a Retry.
            // Not over a newer edit, which took this one's place.
            await _db.transaction(() async {
              if (await _db.getOutboxOpById(op.id) == null) return;
              await _patchCachedPost(
                  payload['groupId'] as String, payload['postId'] as String,
                  (e) {
                e['content'] = payload['content'];
                _setOrClear(e.cast(), 'color', payload['color'] as String?);
                _setOrClear(e.cast(), 'size', payload['size'] as String?);
              });
              await _db.deleteOutboxOp(op.id);
            });
          } on DioException catch (e) {
            // Edits are last-write-wins; a 409 means an idempotency-key clash,
            // not a conflict to resolve. Drop the op and let refresh/SSE
            // reconcile rather than dead-lettering it.
            if (!await _settledByServer(e, payload)) rethrow;
          }
          await _db.deleteOutboxOp(op.id);
        },
        _positionOp: (op, payload) async {
          if (await _waitsForCreate(op, payload)) return;
          // The cache already holds the new position; no refetch needed on the
          // origin device. Other members reconcile via the pinwall:post_moved
          // SSE broadcast the server emits.
          try {
            await _remote.updatePostPosition(
              payload['groupId'] as String,
              payload['postId'] as String,
              x: (payload['x'] as num).toDouble(),
              y: (payload['y'] as num).toDouble(),
              idempotencyKey: op.idempotencyKey,
            );
            // Back on screen if a refusal had taken it off before a Retry.
            await _db.transaction(() async {
              if (await _db.getOutboxOpById(op.id) == null) return;
              await _patchCachedPostPosition(
                  payload['groupId'] as String,
                  payload['postId'] as String,
                  (payload['x'] as num).toDouble(),
                  (payload['y'] as num).toDouble());
              await _db.deleteOutboxOp(op.id);
            });
          } on DioException catch (e) {
            // Ops queued by older builds reused one idempotency key per post,
            // which the server answers with a bare 409 on the next move.
            // Position is last-write-wins, so drop the move instead of
            // dead-lettering it and let refresh/SSE reconcile.
            if (!await _settledByServer(e, payload)) rethrow;
          }
          await _db.deleteOutboxOp(op.id);
        },
      },
      onSecondAnswer: (op) async {
        final payload = jsonDecode(op.payloadJson) as Map;
        if (payload['groupId'] case final String groupId) {
          unawaited(_answers.readAgain(() => refreshPosts(groupId)));
        }
      },
    );
  }

  /// Whether a refused edit or move needs no retry: a 409 is an
  /// idempotency-key clash on a last-write-wins write, and a 404 means a
  /// housemate deleted the note meanwhile, so it leaves this board too.
  Future<bool> _settledByServer(
    DioException e,
    Map<String, dynamic> payload,
  ) async {
    switch (e.response?.statusCode) {
      case 409:
        return true;
      case 404:
        await _removeCachedPost(
            payload['groupId'] as String, payload['postId'] as String);
        return true;
    }
    return false;
  }

  /// Bookkeeping once the server accepted a queued create: ops still queued
  /// against the temp id (edits, moves) now target the server id, and the
  /// cached temp post becomes the server's row with those edits on top.
  ///
  /// A note deleted meanwhile has its delete queued behind this op. With the
  /// op gone, another tab synced it or the person signed out: nothing here is
  /// this answer's to change any more.
  Future<void> _onCreateSynced(
    OutboxOp op,
    String groupId,
    String? tempId,
    PinwallPost created,
  ) async {
    await _db.transaction(() async {
      if (tempId != null) {
        keepNoteSeed(from: tempId, to: created.id);
        _db.noteSyncedId(tempId, created.id, also: _syncedIds);
      }
      if (await _db.getOutboxOpById(op.id) == null) return;
      await _db.deleteOutboxOp(op.id);
      if (tempId != null) {
        await _db.rewriteOutboxPayloadIds(oldId: tempId, newId: created.id);
        await _db.rewriteOutboxEntityIds(oldId: tempId, newId: created.id);
      }
      final row = await _db.getPinwallPostsOnce(groupId);
      // A refresh may have brought the server's row already.
      final current = _decodeEntries(row?.postsJson)
        ..removeWhere((e) => e['id'] == created.id);
      final index = current.indexWhere((e) => e['id'] == tempId);
      if (index >= 0) {
        current[index] = created.toJson();
      } else {
        current.insert(0, created.toJson());
      }
      await _db.upsertPinwallPosts(
        groupId: groupId,
        postsJson: jsonEncode(await withPendingWrites(_db, groupId, current)),
      );
    });
  }

  /// Whether an edit, move or delete targets a note whose create has not
  /// synced yet. It stays queued (without spending an attempt) until the
  /// create lands and retargets it. When the create failed for good, the op
  /// is parked with it, so "Retry" re-sends both in order; with no create
  /// left at all (it was discarded), the op can never be sent and is dropped.
  Future<bool> _waitsForCreate(
    OutboxOp op,
    Map<String, dynamic> payload,
  ) async {
    final postId = payload['postId'] as String?;
    if (postId == null || !_isLocalId(postId)) return false;
    if (!await waitsForQueuedCreate(_db, op,
        createType: _createOp, entityId: postId)) {
      await _db.deleteOutboxOp(op.id);
    }
    return true;
  }

  static List<Map<String, dynamic>> _decodeEntries(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return [
        for (final e in decoded)
          if (e is Map) e.cast<String, dynamic>(),
      ];
    } catch (_) {
      return [];
    }
  }

  List<PinwallPost> _decode(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => PinwallPost.fromJson(m.cast<String, dynamic>()))
          .toList();
    } catch (_) {
      return const [];
    }
  }
}
