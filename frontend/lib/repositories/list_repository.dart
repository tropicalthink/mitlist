import 'dart:async';
import 'dart:convert';
import 'dart:math' show max, min;

import 'package:collection/collection.dart';
import 'package:dio/dio.dart' show DioException;
import 'package:clock/clock.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:uuid/uuid.dart';

import '../models/list_models.dart';
import '../utils/coalesced_refresh.dart';
import '../utils/list_line_match.dart';
import '../utils/synced_list_ids.dart';
import '../utils/uuid_validation.dart';
import '../services/api_error_mapper.dart';
import '../services/auth_service.dart' show refusedUnknownField;
import '../services/list_service.dart';
import '../services/error_reporter.dart';
import '../services/scan/receipt_purchase_matcher.dart' show ReceiptPurchase;
import '../services/learning_service.dart';
import '../services/scan/local_item_promotion_service.dart';
import '../services/scan/resolution/string_sim.dart' show normaliseText;
import '../services/product_events.dart';
import '../services/response_cache_interceptor.dart';
import '../services/sse_service.dart';
import '../storage/app_database.dart';
import '../moments/ink_makers.dart';
import 'grocery_repository.dart';
import 'outbox_drainer.dart';
import 'outbox_error_classifier.dart';
import 'server_answers.dart';
import '../utils/silent_failure.dart';

part 'list_live.dart';

/// A list created on this device that the server has now accepted: [from] is
/// the temporary id it carried while it only existed locally, [to] the
/// server's. Screens still holding [from] (an open list detail, a route) move
/// over to [to].
typedef ListIdChange = ({String from, String to});

/// A list item created on this device that the server has now accepted (or a
/// restored item an older server could only re-create): [from] is the id it
/// carried locally, [to] the server's. Anything still holding [from] (the
/// list screen's undo history) moves over to [to].
typedef ListItemIdChange = ({String from, String to});

/// What a clear removed: the rows exactly as they were.
class ClearedListItems {
  const ClearedListItems(this.items);
  const ClearedListItems.none() : items = const [];

  final List<ListItem> items;
}

/// A queued list item op on its way: the op, its payload, and its request.
typedef _QueuedPurchases = ({
  OutboxOp op,
  String groupId,
  List<Map<String, dynamic>> events
});

typedef _QueuedListOp = ({
  OutboxOp op,
  Map<String, dynamic> payload,
  ListOp request
});

/// Sends [ops] one request each, with [ListService.sendListOps]'s outcomes:
/// how an app talks to a server that predates the batch route. Stops after an
/// op to retry later, as the server does.
Future<List<ListOpOutcome>> sendListOpsOneByOne(
    ListService service, List<ListOp> ops) async {
  final outcomes = <ListOpOutcome>[];
  for (final op in ops) {
    try {
      outcomes.add((value: await op.sendAlone(service), error: null));
    } catch (error) {
      outcomes.add((value: null, error: error));
      switch (classifyOutboxError(error)) {
        case OutboxErrorDisposition.transient:
        case OutboxErrorDisposition.unreachable:
          return outcomes;
        case OutboxErrorDisposition.permanent:
        case OutboxErrorDisposition.conflict:
          continue;
      }
    }
  }
  return outcomes;
}

/// A row checked again within this window of its last purchase was unchecked
/// by mistake, not bought twice.
const Duration kPurchaseRecheckWindow = Duration(hours: 12);

/// Purchases this close together count as one shopping trip for "bought
/// together".
const Duration kSameTripWindow = Duration(hours: 3);

/// Why a list's total on the server may differ from the one on screen.
enum UnsentSumChanges {
  none,

  /// Still queued: they go out with a connection.
  queued,

  /// Failed for good: they wait for Retry or Discard in the sync sheet.
  failed,
}

class ListRepository {
  final AppDatabase _db;
  final ListService _remote;
  final Uuid _uuid;
  final bool _autoSync;

  /// Production hook for the sync session: told when a write queued an op,
  /// instead of draining right away. See [_afterLocalWrite].
  final void Function()? _onLocalWrite;

  /// Promotes repeatedly-checked-off words the resolver couldn't map into
  /// household-local canonical items. Defaults to a db-backed instance so
  /// direct constructions (tests) still learn; production injects the same.
  final LocalItemPromotionService _promotionService;
  final LearningService _learning;

  /// Used to push a freshly-promoted alias to the household's other devices.
  /// Optional: when absent (tests / offline construction) promotion still works
  /// locally and the canonical still syncs via the recordPurchase op.
  final GroceryRepository? _groceryRepo;

  bool _isDraining = false;

  /// Set when an op is enqueued while a drain pass is already running. That
  /// pass fetched its batch before the new op existed, so without this flag
  /// the op would sit in the outbox until the next user edit or app resume.
  bool _drainRequested = false;

  SseService? _sseService;
  StreamSubscription<SseEvent>? _sseSub;
  String? _sseGroupId;

  /// An event of a server that only names what changed, or one that has to be
  /// asked about ([_hear]), triggers a refetch of the list's items. A burst of events for one list is coalesced into a single fetch,
  /// and events arriving while a fetch is in flight queue exactly one more.
  late final _sseRefreshes =
      CoalescedRefresh<String>((listId) => refreshItems(listId));

  /// The same for the household's lists (a housemate's new, renamed, archived
  /// or deleted one).
  late final _sseListRefreshes =
      CoalescedRefresh<String>((groupId) => _refreshListsAnew(groupId));

  /// What live events said, per list, until it is written ([_writeNews]).
  final Map<String, _ListNews> _news = {};
  late final _newsWrites = CoalescedRefresh<String>(_writeNews,
      window: const Duration(milliseconds: 40));
  void _writeNewsSoon(String listId) =>
      _db.outside(() => _newsWrites.schedule(listId));

  /// Per household, the last event heard ([SseEvent.order]).
  final Map<String, int> _lastHeard = {};

  /// Lines live events said are gone, with the version they went at.
  final Map<String, int?> _wentAt = {};

  /// Lines the server took off with a clear of this device.
  final Set<String> _clearedHere = {};

  /// Whether to ask for all lists and their lines at once ([_syncLists]);
  /// off after a server said it cannot.
  bool syncsLists = false;

  // Also asked for by a refresh from inside the transaction that writes it.
  void _readItemsSoon(String listId) =>
      _db.outside(() => _sseRefreshes.schedule(listId));
  void _readListsSoon(String groupId) =>
      _db.outside(() => _sseListRefreshes.schedule(groupId));

  /// Numbers every refresh as it asks the server, so an answer that comes in
  /// after a newer one is not laid over it (two refreshes at once is common:
  /// opening a list while an event refetches it).
  int _asked = 0;

  /// Per list and per household, the newest refresh laid into the cache.
  final Map<String, int> _itemsLanded = {};

  /// Per list, how many refreshes had been asked for when that one came in.
  final Map<String, int> _itemsLandedAt = {};
  final Map<String, int> _listsLanded = {};
  final Map<String, int> _listRowLanded = {};

  /// Lists and items an event said are deleted, with the refresh count then:
  /// an answer asked for before that may still hold them.
  final Map<String, int> _deletedElsewhere = {};

  /// Lists of which a refresh left something of the server's aside because a
  /// change of this device still covers it. Read again once their changes are
  /// answered: nothing else would bring it.
  final Set<String> _owedRefresh = {};

  /// Lists whose whole item set has been fetched since this repository was
  /// created (opened, or refreshed by a live event). Others may only hold the
  /// preview lines `_hydrateMissingListPreviews` cached.
  /// Emptied with the device's database: after a sign-out nothing is here.
  Set<String> get _itemsFetched {
    if (!_db.isCurrent(_itemsFetchedSince)) {
      _itemsFetchedLists.clear();
      _itemsFetchedSince = _db.moment;
    }
    return _itemsFetchedLists;
  }

  final Set<String> _itemsFetchedLists = {};
  late DatabaseMoment _itemsFetchedSince = _db.moment;

  /// Prefix of the id a list created on this device carries until its
  /// `createList` op has synced. Never a valid server id, so nothing that
  /// holds one can be mistaken for a list the server knows.
  static const String localListIdPrefix = 'local-';

  /// True for a list created offline that the server does not have yet.
  static bool isLocalListId(String listId) =>
      listId.startsWith(localListIdPrefix);

  /// Server id of every list this repository saw sync, keyed by the temporary
  /// id it was created under. Live screens and in-flight calls can still hold
  /// a temp id; after a restart only an address can ([SyncedListIds]).
  final Map<String, String> _syncedListIds = {};
  final StreamController<ListIdChange> _listIdChanges =
      StreamController<ListIdChange>.broadcast();

  /// Emits when a list created offline reaches the server and its rows move
  /// from the temporary id to the server's.
  Stream<ListIdChange> get listIdChanges => _listIdChanges.stream;

  final StreamController<String> _listsDeletedElsewhere =
      StreamController<String>.broadcast();

  /// Emits the id of a list someone deleted, so the page it is open on can
  /// say so instead of taking more lines for it.
  Stream<String> get listsDeletedElsewhere => _listsDeletedElsewhere.stream;

  /// Synchronous, so a listener (the list screen following the line being
  /// edited) hears of the new id before the watch stream can publish the
  /// rows without the old one.
  final StreamController<ListItemIdChange> _itemIdChanges =
      StreamController<ListItemIdChange>.broadcast(sync: true);

  /// Emits when an item created on this device moves from its temporary id
  /// to the server's (see [ListItemIdChange]).
  Stream<ListItemIdChange> get itemIdChanges => _itemIdChanges.stream;

  /// Server id of every item this repository saw adopted, keyed by the id it
  /// carried before. In memory.
  final Map<String, String> _adoptedItemIds = {};

  /// Items created in this run whose create has not reached the server yet.
  final Set<String> _unsentItemIds = {};

  /// True for an item created in this run that the server does not have yet,
  /// so has nothing for (no photos, for one).
  bool isUnsentItem(String itemId) => _unsentItemIds.contains(itemId);

  /// The id [itemId] is stored under now: the server's when it was a
  /// temporary id that has since synced, otherwise [itemId] itself.
  String resolveItemId(String itemId) {
    var id = itemId;
    for (var hops = 0; hops < 4; hops++) {
      final next = _adoptedItemIds[id] ?? _db.syncedIds[id];
      if (next == null) break;
      id = next;
    }
    return id;
  }

  /// The ops a delete withdrew from an item the server never heard of (its
  /// create, or the restore that brings it back, was still queued), keyed by
  /// item id, so undoing that delete queues exactly the same ops again. In memory: only an open list's
  /// undo history can still ask for them.
  final Map<String, List<OutboxOp>> _withdrawnItemOps = {};

  /// What each check-off's purchase signal changed on this device, newest
  /// last, so undoing the tick can put every count back
  /// ([withdrawQueuedPurchases]). In memory, bounded: undo history is per
  /// visit.
  final List<_PurchaseSignalRecord> _purchaseJournal = [];
  static const int _purchaseJournalCapacity = 500;

  /// The drain pass running now, if any.
  Future<void>? _activeDrain;

  /// While above zero, a drain asked for waits (see [_holdDrains]).
  int _drainHolds = 0;

  /// The id [listId] is stored under now: the server id when it was a
  /// temporary id that has since synced, otherwise [listId] itself.
  /// Also after a restart, for an address that still names the old id.
  String resolveListId(String listId) =>
      _syncedListIds[listId] ??
      _db.syncedIds[listId] ??
      (isLocalListId(listId) ? SyncedListIds.find(listId) : null) ??
      listId;

  /// What a line names (its meal, its chore, the expense of its receipt) by
  /// the id it has now: a screen opened before that synced still says the
  /// one it had on this device, and nothing queued would ever point such a
  /// line at the server's. Asked in the transaction that writes the line.
  String? _knownNow(String? id) => _db.syncedIds[id] ?? id;

  /// Op types whose payload targets one list through its `listId`. A list's
  /// own create orders ahead of all of them, and deleting the list drops them.
  static const List<String> _listScopedOpTypes = [
    'createItem',
    'updateItem',
    'deleteItem',
    'reorderItems',
    'addItemAmount',
    'clearItems',
    'updateList',
    'archiveList',
    'deleteList',
    'setListReminder',
    'restoreItem',
  ];

  ListRepository({
    required AppDatabase db,
    required ListService remote,
    Uuid? uuid,
    bool autoSync = true,
    void Function()? onLocalWrite,
    LocalItemPromotionService? promotionService,
    GroceryRepository? groceryRepo,
  })  : _db = db,
        _remote = remote,
        _uuid = uuid ?? const Uuid(),
        _autoSync = autoSync,
        _onLocalWrite = onLocalWrite,
        _promotionService = promotionService ?? LocalItemPromotionService(db),
        _learning = LearningService(db),
        _groceryRepo = groceryRepo;

  Stream<List<ItemList>> watchListsByGroup(String groupId) {
    return _db
        .watchListsByGroup(groupId)
        .map((rows) => rows.map(_toItemList).toList());
  }

  Future<List<ItemList>> getListsByGroupOnce(String groupId) async {
    final rows = await _db.getListsByGroupOnce(groupId);
    return rows.map(_toItemList).toList();
  }

  /// What stands on each of the household's lists by name, for searching
  /// them; open lines first.
  Future<Map<String, List<String>>> itemNamesByList(String groupId) =>
      _db.itemNamesByList(groupId);

  Stream<List<ListItem>> watchItemsByList(String listId) {
    return _db
        .watchItemsByList(resolveListId(listId))
        .map((rows) => rows.map(_toListItem).toList());
  }

  Future<List<ListItem>> getItemsByListOnce(String listId) async {
    final rows = await _db.getItemsByListOnce(resolveListId(listId));
    return rows.map(_toListItem).toList();
  }

  /// The lines of [listId] as something is about to be merged into them. A
  /// list nobody opened here this run may hold only a preview, or yesterday's
  /// lines, and what is missing would go on it twice: it is read first, for
  /// as long as a person would wait. Offline, what the device has.
  Future<List<ListItem>> getItemsToMergeWith(String listId) async {
    if (!_itemsFetched.contains(resolveListId(listId))) {
      try {
        await refreshItems(listId).timeout(const Duration(seconds: 2));
      } catch (_) {
        // The saved lines are the best there is.
      }
    }
    return getItemsByListOnce(listId);
  }

  /// The cached row of [listId] and its items, in one statement: opening a
  /// list waits on one trip to the database, not one per field.
  Future<({ItemList? list, List<ListItem> items})> getListWithItemsOnce(
      String listId) async {
    final lists = _db.listsTable, items = _db.listItemsTable;
    final rows = await (_db.select(lists).join([
      leftOuterJoin(items, items.listId.equalsExp(lists.id)),
    ])
          ..where(lists.id.equals(resolveListId(listId))))
        .get();
    if (rows.isEmpty) return (list: null, items: const <ListItem>[]);
    return (
      list: _toItemList(rows.first.readTable(lists)),
      items: [
        for (final row in rows)
          if (row.readTableOrNull(items) case final item?) _toListItem(item),
      ],
    );
  }

  /// The cached row of [listId], or null when it is not in the local cache.
  Future<ItemList?> getListOnce(String listId) async {
    final row = await (_db.select(_db.listsTable)
          ..where((t) => t.id.equals(resolveListId(listId))))
        .getSingleOrNull();
    return row == null ? null : _toItemList(row);
  }

  /// Same as [createListOfflineFirst]; kept for callers written against the
  /// old online-only name. The returned list may carry a temporary id.
  Future<ItemList> createList(CreateListRequest req) =>
      createListOfflineFirst(req);

  /// Creates a list locally under a temporary id (see [isLocalListId]) and
  /// queues its `createList` op in the same transaction, so it works offline:
  /// the caller can open it and add items right away. Item ops queued against
  /// the temporary id drain after the create (same drain pass, ordered by
  /// creation time) and are pointed at the server id once it exists; screens
  /// follow the switch through [listIdChanges].
  Future<ItemList> createListOfflineFirst(CreateListRequest req) async {
    final tempId = '$localListIdPrefix${_uuid.v4()}';
    final now = clock.now();
    final local = ItemList(
      id: tempId,
      groupId: req.groupId,
      name: req.name,
      type: req.type,
      itemCount: 0,
      createdAt: now,
      updatedAt: now,
    );
    await _db.transaction(() async {
      await _db.upsertListsRows([_toListsRow(local)]);
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'createList',
        payload: {
          'tempId': tempId,
          'groupId': req.groupId,
          'name': req.name,
          'type': req.type,
        },
        idempotencyKey: 'createList:$tempId',
        entityType: 'list',
        entityId: tempId,
      );
    });
    _afterLocalWrite();
    return local;
  }

  /// The household's lists the server gave (its items go by [_asked]).
  late final _answers = ServerAnswers(_db);

  /// Answers how many lists came: fewer than [limit] when that is all.
  Future<int> refreshLists(String groupId,
      {int limit = 200, int offset = 0}) async {
    if (offset > 0 || !syncsLists) {
      return _refreshListsAnew(groupId, limit: limit, offset: offset);
    }
    // Home, the tab and the launch refresh ask at the same moment.
    final count = await (_refreshing[groupId] ??=
        _refreshListsAnew(groupId).whenComplete(() {
      _refreshing.remove(groupId);
    }));
    return count < _LiveLists._allLists ? min(count, limit - 1) : limit;
  }

  final Map<String, Future<int>> _refreshing = {};

  Future<int> _refreshListsAnew(String groupId,
          {int limit = 200, int offset = 0}) =>
      _answers.refresh((question) async {
        if (offset == 0 && syncsLists) {
          final count = await _syncLists(groupId, question);
          if (count != null) return count;
          syncsLists = false;
        }
        return _refreshLists(groupId, question, limit: limit, offset: offset);
      });

  Future<int> _refreshLists(String groupId, Asked question,
      {required int limit, required int offset}) async {
    // A change that syncs while the fetch is in flight leaves the outbox, and
    // the server's answer may predate it: see [_pendingListChanges].
    final since = _db.moment;
    final asked = ++_asked;
    // Live only: a cached (stale) answer must never be written over the
    // cache and pruned against; offline the refresh fails and the cache
    // stands.
    final remote = await ResponseCacheInterceptor.liveOnly(
        () => _remote.listLists(groupId, limit: limit, offset: offset));
    // Upsert first, never wipe-then-repopulate: a clear before the upsert made
    // the Drift watch stream emit an empty frame, flashing the whole lists
    // grid away on every refresh. Stale local rows (deleted on another device)
    // are pruned only when this page is the complete server set — with a full
    // page we can't tell "missing" from "on a later page".
    //
    // Queued list changes may not have drained yet (the sync session defers
    // them, and offline they wait for the network), so the server copy can
    // predate them: rows still carrying one are merged rather than
    // overwritten. A list deleted or archived here must not come back, and a
    // rename must not flip back to the server's old name.
    //
    // One transaction, so a list made here cannot land between reading what is
    // queued and dropping what is not.
    await _db.transaction(() async {
      if (!_answers.takes('lists:$groupId:$offset', question, answer: remote)) {
        return;
      }
      _listsLanded[groupId] = asked;
      final changes = await _pendingListChanges(since);
      await _db.upsertListsRows(await _mergePendingListChanges(remote, changes,
          asked: asked, since: since));
      if (_db.answeredSince(since).any((op) => op.type == 'updateList')) {
        _readListsSoon(groupId);
      }
      if (offset == 0 && remote.length < limit) {
        // Lists created here and not yet on the server (or only just) are no
        // stale rows.
        await _db.deleteListsForGroupExcluding(
          groupId,
          {...remote.map((l) => l.id), ...changes.created},
        );
      }
    });
    unawaited(_hydrateMissingListPreviews(remote, since));
    return remote.length;
  }

  /// This device's list changes an answer asked for at [since] may not hold
  /// yet: every one still queued (a refused one waits in the sync sheet
  /// instead, and the list shows as the server holds it), and every one the
  /// server answered while that answer was on its way.
  Future<_PendingListChanges> _pendingListChanges(DatabaseMoment since) async {
    final queued = await _db.getOutboxOpsByTypes(
        const ['createList', 'updateList', 'archiveList', 'deleteList']);
    final removed = <String>{};
    final edited = <String>{};
    final created = <String>{};
    final unanswered = <({String name, String type})>[];
    void read(OutboxOp op, {required bool answered}) {
      final payload = _decodePayload(op.payloadJson);
      if (op.type == 'createList') {
        final id = op.entityId;
        if (id == null) return;
        created.addAll([id, resolveListId(id)]);
        final name = payload?['name'];
        if (!answered && outboxOpMayHaveLanded(op) && name is String) {
          unanswered.add(
              (name: name, type: payload?['type'] as String? ?? 'shopping'));
        }
        return;
      }
      final listId = payload?['listId'];
      if (listId is! String || outboxOpFailedForGood(op)) return;
      (op.type == 'updateList' ? edited : removed).add(resolveListId(listId));
    }

    for (final op in _db.answeredSince(since)) {
      read(op, answered: true);
    }
    for (final op in queued) {
      read(op, answered: false);
    }
    return (
      removed: removed,
      edited: edited,
      created: created,
      unanswered: unanswered,
    );
  }

  /// Server [lists] as cache rows, with this device's [changes] over them:
  /// minus the ones deleted or archived here, and with a rename or type
  /// change kept as it is locally. [asked] is the refresh they answer, asked
  /// for at [since]; the lines of those [brought] came with it.
  Future<List<ListsTableCompanion>> _mergePendingListChanges(
    List<ItemList> lists,
    _PendingListChanges changes, {
    required int asked,
    required DatabaseMoment since,
    Set<String> brought = const {},
  }) async {
    final unanswered = [...changes.unanswered];
    final rows = <ListsTableCompanion>[];
    for (final list in lists) {
      if (changes.removed.contains(list.id)) continue;
      if ((_deletedElsewhere[list.id] ?? 0) >= asked) continue;
      if ((_listRowLanded[list.id] ?? 0) > asked) continue;
      _listRowLanded[list.id] = asked;
      final local = await _listRow(list.id);
      if (local == null) {
        // The answer to a create made here was lost: this is its list, which
        // is on screen already under its temporary id. The create is sent
        // again under its key and brings the server's id.
        final mine = unanswered
            .indexWhere((c) => c.name == list.name && c.type == list.type);
        if (mine >= 0) {
          unanswered.removeAt(mine);
          _owedListsRefresh.add(list.groupId);
          continue;
        }
      }
      var row = _toListsRow(list);
      if (local != null) {
        if (changes.edited.contains(list.id)) {
          row = row.copyWith(name: Value(local.name), type: Value(local.type));
        }
        // A server that sends no preview leaves what this device read, and
        // so does an empty list with lines on their way from here. Any other
        // empty list was emptied elsewhere: its lines go, here and inside.
        if (list.itemPreview.isEmpty) {
          final held = list.itemCount == 0
              ? await _db.getItemsByListOnce(list.id)
              : const <ListItemsTableData>[];
          final unsent = held.isEmpty
              ? const <String>{}
              : (await _pendingListWrites(list.id, since)).itemIds;
          final adding = held.any((i) => unsent.contains(i.id));
          if (list.itemCount != 0 || adding) {
            row = row.copyWith(
                itemPreviewJson: Value(local.itemPreviewJson),
                itemCount: adding ? Value(local.itemCount) : row.itemCount);
          } else if (held.isNotEmpty && !brought.contains(list.id)) {
            _readItemsSoon(list.id);
          }
        }
      }
      rows.add(row);
    }
    return rows;
  }

  /// Households whose lists are read again once a create is answered, as
  /// [_owedRefresh] does for items.
  final Set<String> _owedListsRefresh = {};

  Future<ListsTableData?> _listRow(String listId) =>
      (_db.select(_db.listsTable)..where((t) => t.id.equals(listId)))
          .getSingleOrNull();

  Future<ListItemsTableData?> _itemRow(String itemId) =>
      (_db.select(_db.listItemsTable)..where((t) => t.id.equals(itemId)))
          .getSingleOrNull();

  /// Persists a rename into the local cache so screens watching the lists
  /// stream (the lists grid) reflect it immediately, whatever route the user
  /// takes back.
  Future<void> renameListLocal(String listId, String name) =>
      _db.updateListName(resolveListId(listId), name);

  Future<int> refreshItems(String listId,
      {int limit = 500, int offset = 0}) async {
    listId = resolveListId(listId);
    // Not on the server yet: the local rows are the whole list.
    if (isLocalListId(listId)) {
      return (await _db.getItemsByListOnce(listId)).length;
    }
    final since = _db.moment;
    final asked = ++_asked;
    // Pruning compares against the whole list: a full first page is not
    // all of it.
    final remote = offset == 0
        ? await _fetchAllItems(listId, pageSize: limit)
        : await ResponseCacheInterceptor.liveOnly(
            () => _remote.listItems(listId, limit: limit, offset: offset));
    _noteInkMakers(remote);
    await _askReceiptInk();
    await _reconcileListItems(listId, remote,
        since: since, asked: asked, whole: offset == 0);
    if (offset == 0 && _db.isCurrent(since)) _itemsFetched.add(listId);
    return remote.length;
  }

  /// Who ticked what, as the server says, for the ticks' ink (plan 072).
  static void _noteInkMakers(Iterable<ListItem> items) {
    for (final item in items) {
      if (item.checked && item.checkedBy != null) {
        InkMakers.instance.note(item.id, item.checkedBy);
      }
    }
  }

  /// Every item of [listId] on the server, a page of [pageSize] at a time
  /// until a page comes back short.
  Future<List<ListItem>> _fetchAllItems(String listId,
      {int pageSize = 500}) async {
    final all = <ListItem>[];
    // Bounded, in case a server answers every page in full.
    try {
      for (var pages = 0; pages < 40; pages++) {
        final page = await ResponseCacheInterceptor.liveOnly(() =>
            _remote.listItems(listId, limit: pageSize, offset: all.length));
        all.addAll(page);
        if (page.length < pageSize) break;
      }
    } catch (e) {
      // Asked for because something changed there, and nothing else will say
      // so again: read once the server can be reached.
      if (!_isNotFound(e)) _owedRefresh.add(listId);
      rethrow;
    }
    return all;
  }

  /// Lists [fetchUnsyncedItems] is asking for right now: Home and the launch
  /// refresh both call it.
  final Set<String> _unsyncedAsked = {};

  /// Fetches the items of every active list in [groupId] whose whole item set
  /// has not been fetched this session, so counts summed across lists (Home's
  /// "items left") are not limited to the preview lines a list nobody opened
  /// on this device has cached. Once per list per session; a failure is left
  /// for the next call. A few lists at a time: one by one, Home's count
  /// waited a round trip per list.
  Future<void> fetchUnsyncedItems(String groupId) async {
    Future<List<String>> unfetched() async => [
          for (final list in await getListsByGroupOnce(groupId))
            if (!list.isArchived &&
                !isLocalListId(list.id) &&
                !_itemsFetched.contains(list.id))
              list.id,
        ];
    if (syncsLists && (await unfetched()).isNotEmpty) {
      try {
        await refreshLists(groupId);
      } catch (_) {
        return; // As below: the cached preview stands.
      }
    }
    final pending = [
      for (final listId in await unfetched())
        if (_unsyncedAsked.add(listId)) listId,
    ];
    var next = 0;
    Future<void> worker() async {
      while (next < pending.length) {
        final listId = pending[next++];
        try {
          await refreshItems(listId);
        } catch (_) {
          // Offline or a transient failure: the cached preview stands.
        } finally {
          _unsyncedAsked.remove(listId);
        }
      }
    }

    await Future.wait([for (var i = 0; i < 3; i++) worker()]);
  }

  /// Reads the list and its items anew into the database, and answers the list
  /// as the server has it.
  Future<ItemList?> refreshListDetail(String listId) async {
    listId = resolveListId(listId);
    // Created offline and not synced yet: there is nothing to fetch.
    if (isLocalListId(listId)) return null;
    final since = _db.moment;
    final asked = ++_asked;
    final results = await Future.wait<Object>([
      ResponseCacheInterceptor.liveOnly(() => _remote.getList(listId)),
      _fetchAllItems(listId),
    ]);
    final list = results[0] as ItemList;
    final items = results[1] as List<ListItem>;
    await _askReceiptInk();
    await _db.transaction(() async {
      if (!_db.isCurrent(since) || (_listsLanded[list.groupId] ?? 0) > asked) {
        return;
      }
      await _db.upsertListsRows(await _mergePendingListChanges(
          [list], await _pendingListChanges(since),
          asked: asked, since: since));
    });
    await _reconcileListItems(listId, items, since: since, asked: asked);
    return list;
  }

  /// This device's changes to [listId]'s items an answer asked for at [since]
  /// may not hold yet: the ones still queued (see [_shownItemOps]), and the
  /// ones the server answered while that answer was on its way. A write that
  /// synced meanwhile is no longer queued, but the answer can predate it: the
  /// refresh would drop the new item, bring back a deleted or cleared one, or
  /// put back the old value of an edit, with nothing left to correct it (the
  /// app skips its own echoes).
  Future<_PendingListWrites> _pendingListWrites(
      String listId, DatabaseMoment since) async {
    final queued = await _db.getOutboxOpsByTypes(_shownOverItems);
    final answered = [
      for (final op in _db.answeredSince(since))
        if (_shownOverItems.contains(op.type)) op,
    ];
    final itemOps = [
      ...answered.where((op) => op.entityType == 'listItem'),
      ..._shownItemOps([
        for (final op in queued)
          if (op.entityType == 'listItem') op
      ]),
    ];
    final itemIds = <String>{};
    final waiting = {
      for (final op in queued)
        if (op.entityType == 'listItem' && op.entityId != null) op.entityId!,
    };
    // The fields each item has edits of, for the items changed only by edits
    // (a create, a delete or a restore keeps the row as this device has it).
    final fields = <String, Set<String>>{};
    final other = <String>{};
    for (final op in itemOps) {
      final id = resolveItemId(op.entityId!);
      itemIds.add(id);
      final payload =
          op.type == 'updateItem' ? _decodePayload(op.payloadJson) : null;
      final patch = payload?['patch'];
      if (patch is Map) {
        (fields[id] ??= {}).addAll(patch.keys.cast<String>());
      } else {
        other.add(id);
      }
    }
    // A clear or reorder of the whole list is not tied to any one item, so
    // the server copy still shows the rows the clear removed and the order
    // before the reorder.
    var clearsAll = false;
    var clearsChecked = false;
    var reorders = false;
    for (final op in [...answered, ...queued]) {
      if (op.entityType != 'list') continue;
      final payload = _decodePayload(op.payloadJson);
      if (resolveListId(payload?['listId'] as String? ?? '') != listId) {
        continue;
      }
      if (op.type == 'reorderItems') {
        reorders = true;
      } else if (op.type != 'clearItems' || !outboxChangeShows(op)) {
        // Refused, a clear waits in the sync sheet; the items show as the
        // server holds them.
        continue;
      } else if (payload?['onlyChecked'] == true) {
        clearsChecked = true;
      } else {
        clearsAll = true;
      }
    }
    return (
      answered: answered.isNotEmpty,
      itemIds: itemIds,
      waiting: waiting,
      editedFields: {
        for (final MapEntry(:key, :value) in fields.entries)
          if (!other.contains(key)) key: value,
      },
      unanswered: [
        for (final op in queued)
          if (outboxOpMayHaveLanded(op))
            if (_decodePayload(op.payloadJson) case final payload?
                when payload['listId'] == listId)
              if (_itemAddedBy(op.type, payload) ??
                      (op.type == 'addItemAmount' ? op.entityId : null)
                  case final id?)
                (
                  id: resolveItemId(id),
                  name: payload['name'] as String? ?? '',
                  unit: payload['unit'] as String? ?? '',
                  onto: _itemAddedBy(op.type, payload) == null,
                ),
      ],
      restored: {
        for (final op in itemOps)
          if (op.type == 'restoreItem') resolveItemId(op.entityId!),
      },
      clearsAll: clearsAll,
      clearsChecked: clearsChecked,
      reorders: reorders,
    );
  }

  /// The op types [_pendingListWrites] reads.
  static const List<String> _shownOverItems = [
    'createItem',
    'updateItem',
    'deleteItem',
    'addItemAmount',
    'restoreItem',
    'clearItems',
    'reorderItems',
    _widgetRequestOp,
  ];

  /// Lays the server's [serverItems] of [listId], asked for at [since] as
  /// refresh number [asked], into the cache without ever wiping it first:
  /// server rows are upserted (so the watch stream never emits an empty gap),
  /// and only local rows the server no longer has and that no change of this
  /// device explains are removed ([_pendingListWrites]). With [whole] false
  /// the answer is one page, and nothing is removed for being absent.
  ///
  /// An answer that comes in after a sign-out is left out.
  ///
  /// One transaction: a line added between reading what is queued and reading
  /// the rows would look like one the server no longer has.
  Future<void> _reconcileListItems(
    String listId,
    List<ListItem> serverItems, {
    required DatabaseMoment since,
    required int asked,
    bool whole = true,
  }) async {
    await _db.transaction(() async {
      if (!_db.isCurrent(since)) return;
      final pending = await _pendingListWrites(listId, since);
      // Another refresh came in while this one was on its way: which of the
      // two the server wrote last is not knowable. Laid over the other, an
      // older one would take a housemate's new line away again. They agree,
      // or a third one asked for now decides.
      if (asked <= (_itemsLandedAt[listId] ?? 0) &&
          !await _agrees(listId, serverItems, pending, whole: whole)) {
        _owedRefresh.add(listId);
        _readItemsSoon(listId);
        return;
      }
      // They agree: what is there is the later one.
      if ((_itemsLanded[listId] ?? 0) > asked) return;
      _itemsLanded[listId] = asked;
      _itemsLandedAt[listId] = _asked;
      if (whole && !pending.answered) _owedRefresh.remove(listId);
      await _reconcileListItemsNow(listId, serverItems,
          pending: pending, asked: asked, whole: whole);
      await _patchListPreviewFromLocalItems(listId);
    });
  }

  /// Asks the server whether it keeps receipts, before a read of a list is
  /// written: never inside a transaction, as it may be a request.
  Future<void> _askReceiptInk() async {
    final ask = receiptInkLookup;
    if (_receiptInk || ask == null) return;
    try {
      _receiptInk = await ask() == true;
    } catch (_) {
      // Unknown: a stored receipt stays.
    }
  }

  /// The server holds these lines ticked without the receipt this device
  /// keeps for them: the receipt's expense was deleted, which takes the
  /// line's receipt away there and asks open apps to read the list again.
  /// A copy without a receipt otherwise leaves the stored one (see
  /// [_toListItemsRow]), so it goes here, and only when the server is one
  /// that keeps receipts, has heard of that expense, and nothing queued here
  /// is about to tell it of the tick or the receipt.
  Future<void> _forgetReceiptsLetGo(
    List<ListItem> serverItems,
    Map<String, ListItemsTableData> localById,
    _PendingListWrites pending,
  ) async {
    if (!_receiptInk) return;
    for (final item in serverItems) {
      final receipt = localById[item.id]?.tickedByExpenseId;
      if (receipt == null || !item.checked || item.tickedByExpenseId != null) {
        continue;
      }
      if (pending.itemIds.contains(item.id) ||
          !isApiUuid(receipt) ||
          await _db.pendingOpCountForEntity('createExpense', receipt) > 0) {
        continue;
      }
      await (_db.update(_db.listItemsTable)..where((t) => t.id.equals(item.id)))
          .write(const ListItemsTableCompanion(tickedByExpenseId: Value(null)));
    }
  }

  /// Whether [serverItems] say what the cache shows, but for the items this
  /// device has changes of.
  Future<bool> _agrees(
    String listId,
    List<ListItem> serverItems,
    _PendingListWrites pending, {
    required bool whole,
  }) async {
    final local = {
      for (final row in await _db.getItemsByListOnce(listId))
        if (!pending.itemIds.contains(row.id)) row.id: row,
    };
    for (final item in serverItems) {
      if (pending.itemIds.contains(item.id)) continue;
      final row = local.remove(item.id);
      if (row == null) return false;
      if (item.tag != null && row.serverTag != null
          ? item.tag != row.serverTag
          : !_showsSame(item, _toListItem(row))) {
        return false;
      }
    }
    return !whole || local.isEmpty;
  }

  Future<void> _reconcileListItemsNow(
    String listId,
    List<ListItem> serverItems, {
    required _PendingListWrites pending,
    required int asked,
    required bool whole,
  }) async {
    final localRows = await _db.getItemsByListOnce(listId);
    final localById = {for (final row in localRows) row.id: row};
    final serverIds = {for (final item in serverItems) item.id};
    // The answer to a create made here was lost: the server has the item and
    // this device still shows it under its temporary id. Shown as well, it
    // would be there twice until the create is sent again and answered. One
    // taken off again meanwhile would be back.
    // An amount for a line that is still open there went onto that one.
    final open = {
      for (final item in serverItems)
        if (!item.checked) item.id,
    };
    final unanswered = [
      for (final made in pending.unanswered)
        if (!made.onto || !open.contains(made.id)) made,
    ];
    // Something of the server's is left aside for a change of ours.
    var held = false;
    final rows = <ListItemsTableCompanion>[];
    for (var item in serverItems) {
      if ((_deletedElsewhere[item.id] ?? 0) >= asked) continue;
      final local = localById[item.id];
      // Canonical slugs are an on-device enrichment and are intentionally not
      // sent to the list API unless they happen to be API UUIDs. Preserve that
      // enrichment when a server refresh returns the same words without a
      // canonical id. Other words without one were renamed, and a rename drops
      // the old words' link on the server: the local link is the old one.
      if (local != null &&
          item.canonicalItemId == null &&
          _sameItemWords(local.name, item.name)) {
        item = _withCanonicalItemId(item, local.canonicalItemId);
      }
      if (pending.itemIds.contains(item.id)) {
        // A row with an unsynced edit (or delete) keeps its optimistic state:
        // the server still holds the value before it. An item with only edits
        // still takes a housemate's change to the other fields now; the
        // fields this device changed keep its values until its edits sync (a
        // 409 then merges them, [_mergeDisjointEdits]).
        if (local == null) {
          // Should the person take the delete back, this is read again.
          held = true;
          continue;
        }
        final mine = _toListItem(local);
        final same = _showsSame(item, mine);
        final waiting = pending.waiting.contains(item.id);
        if (pending.editedFields[item.id] case final fields?) {
          rows.add(_toListItemsRow(_withLocalFields(
              item, mine, {...fields, if (pending.reorders) 'position'},
              keepVersion: waiting)));
          held = held || !waiting && !same;
        } else {
          held = held || !same;
        }
        continue;
      }
      if (pending.clearsAll || (pending.clearsChecked && item.checked)) {
        held = true;
        continue;
      }
      if (local == null) {
        final mine = _twinIn(unanswered, item, localById);
        if (mine >= 0) {
          unanswered.removeAt(mine);
          held = true;
          continue;
        }
      } else if (pending.reorders && local.position != item.position) {
        item = _withPosition(item, local.position);
        held = true;
      }
      // By the server's mark this row is here as it is there.
      if (item.tag != null && item.tag == local?.serverTag) continue;
      rows.add(_toListItemsRow(item));
    }
    if (rows.isNotEmpty) await _db.upsertListItemsRows(rows);
    await _forgetReceiptsLetGo(serverItems, localById, pending);
    // What was left aside comes with one more refresh: now, when the change
    // that covers it was answered meanwhile, else once it is.
    if (held) {
      _owedRefresh.add(listId);
      if (pending.answered) _readItemsSoon(listId);
    }
    if (!whole) return;

    await _db.deleteListItemsByIds([
      for (final row in localRows)
        if (!serverIds.contains(row.id) && !pending.itemIds.contains(row.id))
          row.id,
    ]);

    // Push any surviving pending (not-yet-synced) rows past the server's max
    // position so they never collide with a synced position and stay
    // appended at the bottom until they sync, matching prior behavior.
    if (pending.reorders) return;
    final pendingRows = localRows.where((r) =>
        !serverIds.contains(r.id) &&
        pending.itemIds.contains(r.id) &&
        // One put back by an undo goes back to its place.
        !pending.restored.contains(r.id));
    await _putBelow(
        pendingRows, serverItems.fold(-1, (last, i) => max(last, i.position)));
  }

  /// Which of the [unanswered] creates of this device [item] came from, whose
  /// line is among [rows] under its temporary id; -1 when none. Or which of
  /// the amounts: the server makes a new line of one whose line a housemate
  /// deleted or ticked, and the old one stands for it until the answer.
  static int _twinIn(
    List<({String id, String name, String unit, bool onto})> unanswered,
    ListItem item,
    Map<String, ListItemsTableData> rows,
  ) =>
      unanswered.indexWhere((made) {
        final row = rows[made.id];
        if (made.onto && row == null) return false;
        // (The line added to may be anyone's.)
        if (!made.onto &&
            row?.addedBy != null &&
            item.addedBy != null &&
            row!.addedBy != item.addedBy) {
          return false;
        }
        // As it was sent, or as it reads now: an edit may have landed too.
        return _sameItemWords(made.name, item.name) && made.unit == item.unit ||
            row != null &&
                _sameItemWords(row.name, item.name) &&
                row.unit == item.unit;
      });

  /// Moves [rows], in their order, to the places after [last].
  Future<void> _putBelow(Iterable<ListItemsTableData> rows, int last) async {
    var pos = last;
    for (final row in rows.toList()
      ..sort((a, b) => a.position.compareTo(b.position))) {
      if (row.position != ++pos) await _setPosition(row.id, pos);
    }
  }

  /// Whether [row] was written from a later copy of the line than [item].
  static bool _isOlder(ListItem item, ListItemsTableData? row) =>
      item.version != null &&
      row?.serverVersion != null &&
      row!.serverVersion! > item.version!;

  /// The row of [item] has what the server had by then, whatever of it a
  /// change still queued covers: no older copy goes over it.
  Future<void> _noteVersion(ListItem item) async {
    if (item.version == null) return;
    await (_db.update(_db.listItemsTable)
          ..where((t) =>
              t.id.equals(item.id) &
              (t.serverVersion.isNull() |
                  t.serverVersion.isSmallerThanValue(item.version!))))
        .write(ListItemsTableCompanion(serverVersion: Value(item.version)));
  }

  Future<void> _setPosition(String itemId, int position) =>
      (_db.update(_db.listItemsTable)..where((t) => t.id.equals(itemId)))
          .write(ListItemsTableCompanion(position: Value(position)));

  /// Whether two copies of an item look the same on screen.
  static bool _showsSame(ListItem a, ListItem b) =>
      const DeepCollectionEquality().equals(_itemFields(a), _itemFields(b));

  /// Whether a change to [listId]'s items waits to be answered.
  Future<bool> _hasQueuedItemOps(String listId) async {
    for (final op in await _db.getOutboxOpsByTypes(_shownOverItems)) {
      if (outboxOpFailedForGood(op)) continue;
      if (_decodePayload(op.payloadJson)?['listId'] == listId) return true;
    }
    return false;
  }

  /// Reads [listId] again when a refresh left something of the server's
  /// aside ([_owedRefresh]) and nothing covers it any more.
  Future<void> _refreshIfOwed(String listId) async {
    if (_news.containsKey(listId)) _writeNewsSoon(listId);
    if (!_owedRefresh.contains(listId) || await _hasQueuedItemOps(listId)) {
      return;
    }
    _owedRefresh.remove(listId);
    _readItemsSoon(listId);
  }

  // ---------------------------------------------------------------------------
  // Offline-first writes (optimistic local + outbox)
  // ---------------------------------------------------------------------------

  Future<ListItem> createItemOfflineFirst(
    String listId,
    CreateListItemRequest req, {
    bool deferImmediateSync = false,
    String? addedBy,
  }) async {
    final tempId = _uuid.v4();
    final now = clock.now();

    // The local row and its durable sync intent are one atomic state change.
    // Otherwise a process death or enqueue failure between the writes leaves
    // an item that can never reach the server. The rows it appends to are read
    // in the same transaction: read before it, items added side by side (a
    // scan, a recipe) all took the same place and the card counted one.
    late final ListItem local;
    await _db.transaction(() async {
      listId = resolveListId(listId);
      final forMealPlanId = _knownNow(req.forMealPlanId);
      final forChoreId = _knownNow(req.forChoreId);
      // Read once and reused for both the append position and the list-card
      // preview. The new row appends one past the highest local position so
      // it lands at the bottom and does not jump when the create syncs.
      final existingRows = await _db.getItemsByListOnce(listId);
      var maxPos = -1;
      for (final r in existingRows) {
        if (r.position > maxPos) maxPos = r.position;
      }
      local = ListItem(
        id: tempId,
        listId: listId,
        name: req.name,
        quantity: req.quantity,
        unit: req.unit,
        note: req.note,
        checked: false,
        position: maxPos + 1,
        priceCents: req.priceCents,
        canonicalItemId: req.canonicalItemId,
        addedBy: addedBy,
        createdAt: now,
        updatedAt: now,
        forMealPlanId: forMealPlanId,
        forChoreId: forChoreId,
      );
      await _db.upsertListItemsRows([_toListItemsRow(local)]);
      await _patchListPreviewFromLocalItems(listId);
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'createItem',
        payload: {
          'listId': listId,
          'tempId': tempId,
          'name': req.name,
          'quantity': req.quantity,
          'unit': req.unit,
          'note': req.note,
          if (req.priceCents != null) 'priceCents': req.priceCents,
          if (req.canonicalItemId != null)
            'canonicalItemId': req.canonicalItemId,
          if (forMealPlanId != null) 'forMealPlanId': forMealPlanId,
          if (forChoreId != null) 'forChoreId': forChoreId,
        },
        idempotencyKey: 'createItem:$tempId',
        entityType: 'listItem',
        entityId: tempId,
      );
    });

    _unsentItemIds.add(tempId);
    // Best-effort immediate sync.
    if (!deferImmediateSync) _afterLocalWrite();
    unawaited(_noteFirstItem(listId));
    return local;
  }

  /// Product events (plans/048 stage 8): the first item added in a household
  /// created or joined on this install. Runs after the write's transaction.
  Future<void> _noteFirstItem(String listId) async {
    final events = ProductEvents.instance;
    if (!events.isEnabled) return;
    // Analytics: a missed first-item event costs nothing the person sees.
    try {
      await events.noteItemAdded(await _db.getListGroupId(listId), 'list_item');
    } catch (_) {}
  }

  /// Offline-first equivalent of [ListService.addItemAmount]: the optimistic
  /// local write happens immediately (so the row appears instantly) and the
  /// additive server merge is replayed from the outbox.
  ///
  /// Merge semantics mirror the backend: a matching open item (same name
  /// and unit, ignoring case and spacing) has its quantity incremented and
  /// keeps its spelling, unit and any note it has; otherwise a new optimistic
  /// row is created. A checked item was bought last time and never takes the
  /// amount, where it would stay out of sight. The queued add carries the
  /// matched row's name and unit, and no note when the row has one, so a
  /// server that matches exactly and replaces notes tops up the same line
  /// and keeps the note. Replaying through the `/items/add` endpoint keeps
  /// multi-device increments additive server-side rather than
  /// last-write-wins.
  Future<ListItem> addItemAmountOfflineFirst(
    String listId, {
    required String name,
    required double amount,
    String unit = '',
    String note = '',
    String? canonicalItemId,
    bool deferImmediateSync = false,
    String? addedBy,
    String? forMealPlanId,
    String? forChoreId,
  }) async {
    final now = clock.now();
    // Read in the transaction that writes, as in [createItemOfflineFirst]:
    // the same word added twice side by side tops up one line instead of
    // making two at one position.
    late final ListItem local;
    String? tempId;
    await _db.transaction(() async {
      listId = resolveListId(listId);
      forMealPlanId = _knownNow(forMealPlanId);
      forChoreId = _knownNow(forChoreId);
      final existingRows = await _db.getItemsByListOnce(listId);
      // The first open line of the name, as the server picks
      // (GetOpenItemByListNameUnit): a ticked one was bought, so an amount
      // added for it is a new line. The list screen reads its undo step and
      // toast by the same rule.
      final existing = matchingLine(
        existingRows.where((r) => !r.checked).map(_toListItem),
        name,
        unit: unit,
      );

      final String entityId;
      var sent = (name: name, unit: unit, note: note);
      if (existing != null) {
        local = ListItem(
          id: existing.id,
          listId: existing.listId,
          name: existing.name,
          quantity: existing.quantity + amount,
          unit: existing.unit,
          note: existing.note.isNotEmpty ? existing.note : note,
          checked: false,
          position: existing.position,
          priceCents: existing.priceCents,
          canonicalItemId: existing.canonicalItemId ?? canonicalItemId,
          claimedBy: existing.claimedBy,
          addedBy: existing.addedBy,
          // A line already for a meal or a chore stays for it, as the
          // server keeps it.
          forMealPlanId: existing.forMealPlanId ?? forMealPlanId,
          forChoreId: existing.forChoreId ?? forChoreId,
          generatedExpenseId: existing.generatedExpenseId,
          createdAt: existing.createdAt,
          updatedAt: now,
        );
        entityId = existing.id;
        sent = (
          name: existing.name,
          unit: existing.unit,
          note: existing.note.isNotEmpty ? '' : note,
        );
      } else {
        tempId = _uuid.v4();
        var maxPos = -1;
        for (final r in existingRows) {
          if (r.position > maxPos) maxPos = r.position;
        }
        local = ListItem(
          id: tempId!,
          listId: listId,
          name: name,
          quantity: amount,
          unit: unit,
          note: note,
          checked: false,
          position: maxPos + 1,
          canonicalItemId: canonicalItemId,
          addedBy: addedBy,
          createdAt: now,
          updatedAt: now,
          forMealPlanId: forMealPlanId,
          forChoreId: forChoreId,
        );
        entityId = tempId!;
      }

      await _db.upsertListItemsRows([_toListItemsRow(local)]);
      await _patchListPreviewFromLocalItems(listId);
      if (existing != null && await _setsQuantity(existing.id)) {
        // The amount goes onto one set here and still on its way. Sent as an
        // amount it can overtake that edit (a housemate changed the line, so
        // it goes twice), which then sets the line back: said as the new
        // total it follows the edit like any later one.
        await _db.enqueueOutbox(
          id: _uuid.v4(),
          type: 'updateItem',
          payload: {
            'listId': listId,
            'itemId': existing.id,
            'patch': UpdateListItemRequest(
              quantity: local.quantity,
              note: sent.note.isEmpty ? null : sent.note,
              forMealPlanId:
                  existing.forMealPlanId == null ? forMealPlanId : null,
              forChoreId: existing.forChoreId == null ? forChoreId : null,
            ).toJson(),
          },
          idempotencyKey: 'updateItem:${existing.id}:${_uuid.v4()}',
          entityType: 'listItem',
          entityId: existing.id,
        );
        return;
      }
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'addItemAmount',
        payload: {
          'listId': listId,
          if (tempId != null) 'tempId': tempId,
          'name': sent.name,
          'amount': amount,
          'unit': sent.unit,
          'note': sent.note,
          if (canonicalItemId != null) 'canonicalItemId': canonicalItemId,
          if (forMealPlanId != null) 'forMealPlanId': forMealPlanId,
          if (forChoreId != null) 'forChoreId': forChoreId,
        },
        // Each add is a distinct additive op, so the key is unique per enqueue
        // to avoid collapsing two separate "+amount" writes into one.
        idempotencyKey: 'addItemAmount:${_uuid.v4()}',
        entityType: 'listItem',
        entityId: entityId,
      );
    });

    final addedId = tempId;
    if (addedId != null) _unsentItemIds.add(addedId);
    if (!deferImmediateSync) _afterLocalWrite();
    return local;
  }

  /// Persists an on-device canonical enrichment without creating a server
  /// update. If the item is still a temp row, its queued create/add payload is
  /// patched in the same transaction so reconciliation retains the link.
  Future<ListItem> setCanonicalItemIdLocal(
    String listId,
    String itemId,
    String? canonicalItemId,
  ) async {
    // Finding the link takes a while, and the item may have reached the
    // server, or changed, since the caller read it: only the link is
    // written, on the item as it is now.
    return _db.transaction(() async {
      final id = resolveItemId(itemId);
      final row = await _itemRow(id);
      if (row == null || row.listId != resolveListId(listId)) {
        throw StateError('list item $itemId not found in local cache');
      }
      await (_db.update(_db.listItemsTable)..where((t) => t.id.equals(id)))
          .write(
              ListItemsTableCompanion(canonicalItemId: Value(canonicalItemId)));
      await _db.updatePendingListItemCanonicalId(
        entityId: id,
        canonicalItemId: canonicalItemId,
      );
      return _withCanonicalItemId(_toListItem(row), canonicalItemId);
    });
  }

  /// Restarts best-effort sync after a caller briefly deferred it to enrich a
  /// durable optimistic row.
  void triggerAutoSync() {
    _afterLocalWrite();
  }

  Future<ListItem> updateItemOfflineFirst(
    String listId,
    String itemId,
    UpdateListItemRequest req,
  ) async {
    // A home screen widget's tick of this item still queued would replay
    // after this change (widget requests drain last) and undo it; this
    // change sets the checked state either way.
    if (req.checked != null) {
      await withdrawWidgetCheck?.call(resolveItemId(itemId));
    }
    late final ListItemsTableData existingRow;
    late final ListItem existing, patched;
    // The item is read in the transaction that writes it, by the id it has
    // by then: read before, it may have synced (and moved to the server's id)
    // or changed by the time the edit is written, which then brought the old
    // row back beside the new one, or undid the other change.
    await _db.transaction(() async {
      listId = resolveListId(listId);
      itemId = resolveItemId(itemId);
      final row = await _itemRow(itemId);
      if (row == null || row.listId != listId) {
        throw StateError('list item $itemId not found in local cache');
      }
      existingRow = row;
      existing = _toListItem(row);
      req = req.pointingAt(_knownNow);
      // A receipt whose expense was deleted since it was saved (in another
      // tab, say) ticks the line and is not named: never sent, the server
      // would hear of it by an id only this device knew.
      if (req.tickedByExpenseId case final receipt?
          when !await _expenseIsHere(receipt)) {
        req = req.pointingAt((id) => id == receipt ? null : id);
      }
      patched = req.applyTo(existing, at: clock.now());
      await _db.upsertListItemsRows([_toListItemsRow(patched)]);
      // The list card previews the first open names by position; a note or an
      // amount leaves it as it is.
      if (patched.name != existing.name ||
          patched.checked != existing.checked ||
          patched.position != existing.position) {
        await _patchListPreviewFromLocalItems(listId);
      }

      // Optimistic-concurrency base: the server updated_at this edit was based
      // on. Skip it when a change is already queued for this item — that chain
      // is all ours, so there's no foreign server base to guard against, and
      // the row's own time is this device's clock (an item not synced yet, an
      // edit before this one): sent, it would conflict with ourselves.
      final expectedUpdatedAt = await _hasQueuedOpFor(itemId)
          ? null
          : existing.updatedAt.toUtc().toIso8601String();
      final patch = req.toJson();

      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'updateItem',
        payload: {
          'listId': listId,
          'itemId': itemId,
          'patch': patch,
          if (expectedUpdatedAt != null) ...{
            'expectedUpdatedAt': expectedUpdatedAt,
            // What the edited fields held in that version: when the server
            // answers 409, a housemate's change to another field can then be
            // told from one to the same field ([_mergeDisjointEdits]).
            'base': {
              for (final field in patch.keys)
                if (_itemFields(existing).containsKey(field))
                  field: _itemFields(existing)[field],
            },
          },
        },
        idempotencyKey: 'updateItem:$itemId:${_uuid.v4()}',
        entityType: 'listItem',
        entityId: itemId,
      );
    });

    // Purchase telemetry for a check-off runs after the edit has committed.
    // It writes in a transaction of its own and fires best-effort network
    // work; inside the edit's transaction that work outlived the transaction
    // and every later local write failed as "used after being closed".
    if ((req.checked ?? false) && !existing.checked) {
      await _recordPurchaseSignal(listId, itemId, existingRow);
    }

    _afterLocalWrite();
    return patched;
  }

  Future<bool> _expenseIsHere(String id) async =>
      await (_db.select(_db.expensesTable)..where((t) => t.id.equals(id)))
          .getSingleOrNull() !=
      null;

  Future<bool> _hasQueuedOpFor(String itemId) async =>
      (await (_db.select(_db.outboxOps)
                ..where((t) =>
                    t.entityType.equals('listItem') &
                    t.entityId.equals(itemId) &
                    // Not a widget's add of it, which its answer settles.
                    t.id.equals(itemId).not())
                ..limit(1))
              .get())
          .isNotEmpty;

  /// Deletes a home screen widget's queued tick of an item, unless it is
  /// being sent (set by `WidgetOpsRepository`).
  Future<void> Function(String itemId)? withdrawWidgetCheck;

  // ---------------------------------------------------------------------------
  // Changes made outside the app: home screen widgets, Siri, quick add
  // (plans/047). The native side already queued the request, and the app
  // replays it as a `widgetRequest` outbox op, so these only touch the cache.
  // ---------------------------------------------------------------------------

  /// Shows [itemId] as checked in the local cache. No-op when it is not
  /// cached (a household the app has not opened yet).
  Future<void> applyExternalCheck(String listId, String itemId) async {
    final row = await _db.transaction(() async {
      listId = resolveListId(listId);
      itemId = resolveItemId(itemId);
      final row = await _itemRow(itemId);
      if (row == null || row.listId != listId || row.checked) return null;
      await (_db.update(_db.listItemsTable)..where((t) => t.id.equals(itemId)))
          .write(const ListItemsTableCompanion(checked: Value(true)));
      return row;
    });
    // A check-off from the widget is a purchase like one in the app.
    if (row != null) await _recordPurchaseSignal(listId, itemId, row);
  }

  /// Records the purchase for a check-off the widget already delivered to the
  /// server itself. A no-op when the row is not cached, and a repeat within
  /// [kPurchaseRecheckWindow] counts once.
  Future<void> recordExternalPurchase(String listId, String itemId) async {
    final row = await _itemRow(resolveItemId(itemId));
    if (row == null) return;
    await _recordPurchaseSignal(row.listId, row.id, row);
  }

  /// Shows an item added outside the app under [tempId] (the native op id)
  /// until its request syncs and [applyServerItem] swaps in the server row.
  /// No-op when the list is not cached.
  Future<void> applyExternalAdd(
    String listId, {
    required String tempId,
    required String name,
  }) async {
    await _db.transaction(() async {
      listId = resolveListId(listId);
      if (await _db.getListGroupId(listId) == null) return;
      // Shown already, or synced since: it has the server's id then.
      if (await _itemRow(resolveItemId(tempId)) != null) return;
      final rows = await _db.getItemsByListOnce(listId);
      var maxPos = -1;
      for (final r in rows) {
        if (r.position > maxPos) maxPos = r.position;
      }
      final now = clock.now();
      await _db.upsertListItemsRows([
        _toListItemsRow(ListItem(
          id: tempId,
          listId: listId,
          name: name,
          quantity: 1,
          unit: '',
          note: '',
          checked: false,
          position: maxPos + 1,
          createdAt: now,
          updatedAt: now,
        )),
      ]);
      await _patchListPreviewFromLocalItems(listId);
    });
  }

  /// The server answered "Generate expense" on [listId] with [expenseId]: its
  /// priced lines are covered now, which a shopping trip leaves out.
  Future<void> markListCharged(String listId, String expenseId) =>
      _db.markListItemsCharged(expenseId, listId: resolveListId(listId));

  /// Stores an item as the server returned it. With [tempId], replaces that
  /// optimistic row and points queued ops at the server id.
  Future<void> applyServerItem(ListItem server, {String? tempId}) async {
    final swap = tempId != null && tempId != server.id;
    await _db.transaction(() async {
      if (swap) {
        await _adoptServerItemId(tempId, server);
      } else if (!await _hasQueuedOpFor(server.id) &&
          !_isOlder(server, await _itemRow(server.id))) {
        // Changed again here meanwhile, the row stays as this device has it.
        await _db.upsertListItemsRows([_toListItemsRow(server)]);
      }
      await _patchListPreviewFromLocalItems(server.listId);
    });
    if (swap) _announceItemId(tempId, server.id);
  }

  /// Drops the optimistic row of an outside add the server refused.
  Future<void> discardExternalAdd(String listId, String tempId) =>
      _db.transaction(() async {
        await _db.deleteListItemsByIds([tempId]);
        await _patchListPreviewFromLocalItems(resolveListId(listId));
      });

  Future<void> deleteListLocal(String listId) => _db.transaction(() async {
        listId = resolveListId(listId);
        await (_db.delete(_db.listsTable)..where((t) => t.id.equals(listId)))
            .go();
        await _db.deleteItemsForList(listId);
      });

  Future<void> reorderItemsOfflineFirst(
    String listId,
    List<String> itemIdsInOrder,
  ) async {
    await _db.transaction(() async {
      listId = resolveListId(listId);
      final order = [for (final id in itemIdsInOrder) resolveItemId(id)];
      final there = {
        for (final row in await _db.getItemsByListOnce(listId))
          row.id: row.position,
      };
      for (final (i, id) in order.indexed) {
        if (there[id] case final position? when position != i) {
          await _setPosition(id, i);
        }
      }
      await _patchListPreviewFromLocalItems(listId);
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'reorderItems',
        payload: {'listId': listId, 'itemIds': order},
        idempotencyKey: 'reorderItems:$listId:${_uuid.v4()}',
        entityType: 'list',
        entityId: listId,
      );
    });

    _afterLocalWrite();
  }

  /// Deletes [itemId] locally and queues a `deleteItem`. An item the server
  /// cannot have (its create is still queued and never went out, or was
  /// refused) needs no request at all: its queued ops are withdrawn instead,
  /// and kept for [restoreItemsOfflineFirst] to queue again on undo. One
  /// whose create went out unanswered may be on the server: the create
  /// stays and the delete follows it.
  Future<void> deleteItemOfflineFirst(String listId, String itemId) async {
    var queued = false;
    await _holdDrains(() async {
      final canWithdraw = !_isDraining;
      await _db.transaction(() async {
        listId = resolveListId(listId);
        itemId = resolveItemId(itemId);
        await (_db.delete(_db.listItemsTable)
              ..where((t) => t.id.equals(itemId)))
            .go();
        await _patchListPreviewFromLocalItems(listId);
        if (canWithdraw && await _withdrawNeverSentItem(itemId)) return;
        if (canWithdraw && await _withdrawUnsentRestore(itemId)) return;
        await _queueDeleteItem(listId, itemId);
        queued = true;
      });
    });
    if (queued) _afterLocalWrite();
  }

  /// Queues a `deleteItem` under a key of its own. The server answers a key
  /// it has seen with that request's answer for 7 days, so a second delete of
  /// the item (after an undo put it back) under the first one's key would be
  /// answered "deleted" and delete nothing.
  Future<void> _queueDeleteItem(String listId, String itemId) async {
    // Of an earlier delete, never undone.
    _withdrawnItemOps.remove(itemId);
    final opId = _uuid.v4();
    await _db.enqueueOutbox(
      id: opId,
      type: 'deleteItem',
      payload: {'listId': listId, 'itemId': itemId},
      idempotencyKey: 'deleteItem:$itemId:$opId',
      entityType: 'listItem',
      entityId: itemId,
    );
  }

  /// Withdraws a queued `restoreItem` of [itemId] that never went out: the
  /// delete it undid stands on the server, so deleting the item again (a
  /// redo) needs no request, and housemates never see it come back. What was
  /// done to the item since goes with it, into [_withdrawnItemOps]: left
  /// queued, an amount added would make a new line of it. Runs inside the
  /// caller's transaction, with no drain running. Returns whether it did.
  Future<bool> _withdrawUnsentRestore(String itemId) async {
    final ops = await (_db.select(_db.outboxOps)
          ..where((t) =>
              t.entityType.equals('listItem') &
              t.entityId.equals(itemId) &
              t.type.equals('deleteItem').not() &
              t.sent.equals(false)))
        .get();
    if (!ops.any((op) => op.type == 'restoreItem')) return false;
    await _db.deleteOutboxOps([for (final op in ops) op.id]);
    _withdrawnItemOps[itemId] = ops;
    return true;
  }

  /// When [itemId]'s create is still queued and the server cannot have the
  /// row ([dropCreateIfUnsent]), removes every queued op of the item and
  /// remembers them in [_withdrawnItemOps]. Runs inside the caller's
  /// transaction, with no drain running. Returns whether it did.
  Future<bool> _withdrawNeverSentItem(String itemId) async {
    final ops = await (_db.select(_db.outboxOps)
          ..where((t) =>
              t.entityType.equals('listItem') & t.entityId.equals(itemId))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
    final create = ops.firstWhereOrNull((op) =>
        op.type == 'createItem' ||
        (op.type == 'addItemAmount' &&
            _decodePayload(op.payloadJson)?['tempId'] == itemId));
    if (create == null || !await dropCreateIfUnsent(_db, create)) {
      return false;
    }
    await (_db.delete(_db.outboxOps)
          ..where((t) => t.id.isIn([for (final op in ops) op.id])))
        .go();
    _withdrawnItemOps[itemId] = ops;
    return true;
  }

  /// Offline-first bulk check / uncheck. Flips every row whose `checked`
  /// differs from [checked] in a single local write — one stream emit, so the
  /// whole list updates at once — records a purchase signal for each item that
  /// becomes checked, then queues one `updateItem` per row for the server.
  /// Returns the ids it flipped.
  Future<List<String>> setAllCheckedOfflineFirst(
    String listId, {
    required bool checked,
  }) =>
      setItemsCheckedOfflineFirst(listId, null, checked: checked);

  /// [setAllCheckedOfflineFirst] for just [itemIds] (every row when null):
  /// rows already at [checked], or not cached, are left alone. Returns the
  /// ids it flipped.
  Future<List<String>> setItemsCheckedOfflineFirst(
    String listId,
    Iterable<String>? itemIds, {
    required bool checked,
  }) async {
    bool isTarget(ListItemsTableData row, Set<String>? only) =>
        row.checked != checked && (only == null || only.contains(row.id));
    // As in [updateItemOfflineFirst]: a widget's tick still queued would
    // replay after this change and undo it.
    if (withdrawWidgetCheck case final withdraw?) {
      final only = itemIds?.map(resolveItemId).toSet();
      for (final r in await _db.getItemsByListOnce(resolveListId(listId))) {
        if (isTarget(r, only)) await withdraw(r.id);
      }
    }

    final now = clock.now();
    var targets = const <ListItemsTableData>[];
    // The rows and their sync intents are one atomic change, as for a single
    // edit: a process death between them must not leave checks the server
    // never hears about. A tick (or untick) still queued and unsent that this
    // change takes straight back is withdrawn instead: the server never hears
    // of either (the undo arrow on a tick, while the list holds the outbox).
    await _holdDrains(() => _db.transaction(() async {
          final canWithdraw = !_isDraining;
          listId = resolveListId(listId);
          final only = itemIds?.map(resolveItemId).toSet();
          targets = [
            for (final r in await _db.getItemsByListOnce(listId))
              if (isTarget(r, only)) r,
          ];
          if (targets.isEmpty) return;
          await (_db.update(_db.listItemsTable)
                ..where((t) => t.id.isIn([for (final r in targets) r.id])))
              .write(ListItemsTableCompanion(
            checked: Value(checked),
            // A tick or untick by hand is no receipt's.
            tickedByExpenseId: const Value(null),
            updatedAt: Value(now),
          ));
          await _patchListPreviewFromLocalItems(listId);
          for (final r in targets) {
            if (canWithdraw && await _withdrawQueuedCheck(r.id, !checked)) {
              continue;
            }
            await _db.enqueueOutbox(
              id: _uuid.v4(),
              type: 'updateItem',
              payload: {
                'listId': listId,
                'itemId': r.id,
                'patch': UpdateListItemRequest(checked: checked).toJson(),
              },
              idempotencyKey: 'updateItem:${r.id}:${_uuid.v4()}',
              entityType: 'listItem',
              entityId: r.id,
            );
          }
        }));
    if (targets.isEmpty) return const [];

    // Purchase telemetry runs after the commit, for the reason given in
    // [updateItemOfflineFirst].
    if (checked) {
      final notYetRecorded = targets.map((row) => row.id).toSet();
      for (final row in targets) {
        notYetRecorded.remove(row.id);
        await _recordPurchaseSignal(
          listId,
          row.id,
          row,
          excludedPeerItemIds: notYetRecorded,
        );
      }
    }

    _afterLocalWrite();
    return [for (final r in targets) r.id];
  }

  /// Deletes the newest queued op of [itemId] when it is an unsent
  /// `updateItem` that only set `checked` to [checked]. Runs inside the
  /// caller's transaction, with no drain running. Returns whether it did.
  Future<bool> _withdrawQueuedCheck(String itemId, bool checked) async {
    final newest = await (_db.select(_db.outboxOps)
          ..where((t) =>
              t.entityType.equals('listItem') & t.entityId.equals(itemId))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
          ..limit(1))
        .getSingleOrNull();
    if (newest == null ||
        newest.type != 'updateItem' ||
        outboxOpMayHaveLanded(newest)) {
      return false;
    }
    final patch = _decodePayload(newest.payloadJson)?['patch'];
    if (patch is! Map || patch.length != 1 || patch['checked'] != checked) {
      return false;
    }
    await _db.deleteOutboxOp(newest.id);
    return true;
  }

  /// Offline-first clear. Deletes the matching rows locally in one write (one
  /// stream emit, so the list empties instantly) and queues a delete for each,
  /// by its id. The server's own clear takes what the list holds when it
  /// arrives: lines ticked or added since would go with it, and a line whose
  /// tick is still on its way would stay. Returns the rows it removed.
  Future<ClearedListItems> clearItemsOfflineFirst(
    String listId, {
    required bool onlyChecked,
  }) async {
    var targets = const <ListItemsTableData>[];
    await _holdDrains(() => _db.transaction(() async {
          final canWithdraw = !_isDraining;
          listId = resolveListId(listId);
          targets = [
            for (final row in await _db.getItemsByListOnce(listId))
              if (row.checked || !onlyChecked) row,
          ];
          if (targets.isEmpty) return;
          await _db.deleteListItemsByIds([for (final row in targets) row.id]);
          await _patchListPreviewFromLocalItems(listId);
          for (final row in targets) {
            // One bought and cleared before it ever went out still goes: the
            // household hears it was added and ticked.
            if (canWithdraw &&
                !row.checked &&
                await _withdrawNeverSentItem(row.id)) {
              continue;
            }
            if (canWithdraw && await _withdrawUnsentRestore(row.id)) continue;
            await _queueDeleteItem(listId, row.id);
          }
        }));
    if (targets.isEmpty) return const ClearedListItems.none();

    _afterLocalWrite();
    return ClearedListItems([for (final row in targets) _toListItem(row)]);
  }

  // ---------------------------------------------------------------------------
  // Undo (the list screen's undo / redo arrows)
  // ---------------------------------------------------------------------------

  /// Runs [body] with drains held back, so an op [body] finds still queued
  /// cannot be picked up by a drain that starts halfway through. A drain
  /// already running is not stopped: [body] checks [_isDraining] itself and
  /// leaves ops alone when one is. A drain asked for meanwhile runs after.
  Future<T> _holdDrains<T>(Future<T> Function() body) async {
    _drainHolds++;
    try {
      return await body();
    } finally {
      _drainHolds--;
      if (_drainHolds == 0 && _drainRequested && !_isDraining) {
        unawaited(drainOutboxOnce());
      }
    }
  }

  /// Puts [item] back exactly as it was: same id, position, checked state,
  /// canonical link (and so its photos, which hang off the id on the server).
  /// See [restoreItemsOfflineFirst].
  Future<void> restoreItemOfflineFirst(ListItem item) =>
      restoreItemsOfflineFirst(item.listId, [item]);

  /// Puts deleted or cleared rows back exactly as they were. A delete never
  /// sent, with no drain running, is simply withdrawn: the server never hears
  /// of it. Otherwise the server already
  /// removed the row (or is about to), and a `restoreItem` op asks it to put
  /// the same row back; an older server without that route gets the row
  /// re-created instead, and the new id is announced on [itemIdChanges].
  ///
  /// Nothing here records a purchase, even for a checked row.
  Future<void> restoreItemsOfflineFirst(
    String listId,
    List<ListItem> items,
  ) async {
    if (items.isEmpty) return;
    await _holdDrains(() async {
      final canWithdraw = !_isDraining;
      await _db.transaction(() async {
        listId = resolveListId(listId);
        for (final snapshot in items) {
          // It may have reached the server, and so changed ids, since.
          final item = _withIds(snapshot, resolveItemId(snapshot.id), listId);
          await _db.upsertListItemsRows([_toListItemsRow(item)]);
          // Never reached the server: queue its own create (and edits) again,
          // exactly as they were, instead of asking the server to restore it.
          final withdrawnOps = _withdrawnItemOps.remove(item.id);
          if (withdrawnOps != null) {
            for (final op in withdrawnOps) {
              // Its list, or what it is for, may have synced since.
              final payload = {
                for (final MapEntry(:key, :value)
                    in _decodePayload(op.payloadJson)!.entries)
                  key: value is String ? resolveListId(value) : value,
              };
              await _db.into(_db.outboxOps).insert(
                  op.copyWith(payloadJson: jsonEncode(payload)),
                  mode: InsertMode.insertOrReplace);
            }
            continue;
          }
          if (canWithdraw) {
            final withdrawn = await (_db.delete(_db.outboxOps)
                  ..where((t) =>
                      t.type.equals('deleteItem') &
                      t.entityId.equals(item.id) &
                      t.sent.equals(false)))
                .go();
            if (withdrawn > 0) continue;
          }
          await _db.enqueueOutbox(
            id: _uuid.v4(),
            type: 'restoreItem',
            payload: {
              'listId': listId,
              'itemId': item.id,
              'name': item.name,
              'item': {
                'name': item.name,
                'quantity': item.quantity,
                'unit': item.unit,
                'note': item.note,
                if (item.priceCents != null) 'priceCents': item.priceCents,
                'checked': item.checked,
                'position': item.position,
                if (item.canonicalItemId != null)
                  'canonicalItemId': item.canonicalItemId,
              },
              if (_missedEdits[item.id] case final missed?) 'patch': missed,
            },
            idempotencyKey: 'restoreItem:${item.id}:${_uuid.v4()}',
            entityType: 'listItem',
            entityId: item.id,
          );
        }
        await _patchListPreviewFromLocalItems(listId);
      });
    });
    _afterLocalWrite();
    await _refreshIfOwed(listId);
  }

  /// Removes [itemIds] in one local write, queueing a `deleteItem` for each
  /// (redoing a clear removes exactly the rows it removed the first time).
  Future<void> deleteItemsOfflineFirst(
    String listId,
    Iterable<String> itemIds,
  ) async {
    if (itemIds.isEmpty) return;
    var queued = false;
    await _holdDrains(() async {
      final canWithdraw = !_isDraining;
      await _db.transaction(() async {
        listId = resolveListId(listId);
        final ids = itemIds.map(resolveItemId).toSet().toList();
        await (_db.delete(_db.listItemsTable)..where((t) => t.id.isIn(ids)))
            .go();
        await _patchListPreviewFromLocalItems(listId);
        for (final itemId in ids) {
          if (canWithdraw && await _withdrawNeverSentItem(itemId)) continue;
          if (canWithdraw && await _withdrawUnsentRestore(itemId)) continue;
          await _queueDeleteItem(listId, itemId);
          queued = true;
        }
      });
    });
    if (queued) _afterLocalWrite();
  }

  /// Takes back the purchase signals ticking [itemIds] recorded at or after
  /// [since] (an undone tick was not a purchase), where that is still
  /// possible on this device: the queued `recordPurchase` op is withdrawn and
  /// everything the tick counted locally is put back exactly — the
  /// purchase-history row, the bought-together pair counts, the
  /// unrecognised-word tally and a promotion it minted (see [_reverseSignal]).
  /// A tick that only moved the tally (a word below the promotion threshold)
  /// has its tally put back too.
  ///
  /// A purchase whose op already went out, answered or not (the app was paused
  /// mid-visit, a flush ran) is left alone, counts included: there is no route
  /// to withdraw it, and its history row keeps a re-tick within
  /// [kPurchaseRecheckWindow] from counting twice. Returns how many purchases
  /// were withdrawn.
  Future<int> withdrawQueuedPurchases(
    Iterable<String> itemIds, {
    required DateTime since,
  }) async {
    final ids = itemIds.map(resolveItemId).toSet();
    final asked = itemIds.toSet();
    if (ids.isEmpty) return 0;
    return _holdDrains(() async {
      if (_isDraining) return 0;
      return _db.transaction(() async {
        var withdrawn = 0;
        final journalled = <String>{};
        final records = [
          for (final record in _purchaseJournal.reversed)
            if ((ids.contains(record.itemId) ||
                    asked.contains(record.itemId) ||
                    ids.contains(resolveItemId(record.itemId))) &&
                !record.at.isBefore(since))
              record,
        ];
        for (final record in records) {
          final eventId = record.eventId;
          if (eventId != null) {
            journalled.add(eventId);
            final removed = await (_db.delete(_db.outboxOps)
                  ..where((t) =>
                      t.type.equals('recordPurchase') &
                      t.entityId.equals(eventId) &
                      t.sent.equals(false)))
                .go();
            // Already sent: the server counts it, so this device does too.
            if (removed == 0) continue;
            withdrawn++;
          }
          await _reverseSignal(record);
          _purchaseJournal.remove(record);
        }

        // Purchases recorded before this repository's journal (another
        // instance, a restart): withdraw the row and op as before.
        final rows = await (_db.select(_db.purchaseHistoryTable)
              ..where((t) =>
                  t.listItemId.isIn({...ids, ...asked}.toList()) &
                  t.purchasedAt.isBiggerOrEqualValue(since)))
            .get();
        for (final row in rows) {
          if (journalled.contains(row.id)) continue;
          final removed = await (_db.delete(_db.outboxOps)
                ..where((t) =>
                    t.type.equals('recordPurchase') &
                    t.entityId.equals(row.id) &
                    t.sent.equals(false)))
              .go();
          if (removed == 0) continue;
          await (_db.delete(_db.purchaseHistoryTable)
                ..where((t) => t.id.equals(row.id)))
              .go();
          withdrawn++;
        }
        return withdrawn;
      });
    });
  }

  static ListItem _withIds(ListItem item, String id, String listId) => ListItem(
        id: id,
        listId: listId,
        name: item.name,
        quantity: item.quantity,
        unit: item.unit,
        note: item.note,
        checked: item.checked,
        position: item.position,
        priceCents: item.priceCents,
        canonicalItemId: item.canonicalItemId,
        claimedBy: item.claimedBy,
        addedBy: item.addedBy,
        forMealPlanId: item.forMealPlanId,
        forChoreId: item.forChoreId,
        tickedByExpenseId: item.tickedByExpenseId,
        generatedExpenseId: item.generatedExpenseId,
        createdAt: item.createdAt,
        updatedAt: item.updatedAt,
      );

  // ---------------------------------------------------------------------------
  // Offline-first list writes
  // ---------------------------------------------------------------------------

  /// Renames and/or retypes a list. The cache changes at once and the change
  /// is queued as an `updateList` op. A list whose create has not gone out
  /// yet has that create rewritten instead, so it is created under the new
  /// name rather than created and then renamed. A create that went out
  /// unanswered is left as sent: the server answers its key with a 409 for
  /// any other body, so the rename waits behind it as an `updateList`.
  Future<void> updateListOfflineFirst(
    String listId,
    UpdateListRequest req,
  ) async {
    final patch = req.toJson();
    if (patch.isEmpty) return;
    var queued = false;
    await _db.transaction(() async {
      listId = resolveListId(listId);
      await (_db.update(_db.listsTable)..where((t) => t.id.equals(listId)))
          .write(ListsTableCompanion(
        name: req.name == null ? const Value.absent() : Value(req.name!),
        type: req.type == null ? const Value.absent() : Value(req.type!),
      ));

      final create = await _queuedCreateList(listId);
      if (create != null && !outboxOpMayHaveLanded(create)) {
        final payload = _decodePayload(create.payloadJson) ?? {};
        payload.addAll(patch);
        await _writeOutboxPayload(create.id, payload);
        return;
      }

      // Fold an edit not sent yet (nor refused) into this one, so a burst of
      // renames syncs as the last name instead of every intermediate one.
      final older = (await _db.getOutboxOpsByType('updateList'))
          .where((op) => op.entityId == listId)
          .toList();
      final merged = <String, dynamic>{};
      for (final op in older.where(outboxOpTakesFold)) {
        final previous = _decodePayload(op.payloadJson)?['patch'];
        if (previous is Map) merged.addAll(previous.cast<String, dynamic>());
        await _db.deleteOutboxOp(op.id);
      }
      merged.addAll(patch);
      await dropReplacedFields(_db, older, merged);
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'updateList',
        payload: {'listId': listId, 'name': req.name, 'patch': merged},
        idempotencyKey: 'updateList:$listId:${_uuid.v4()}',
        entityType: 'list',
        entityId: listId,
      );
      queued = true;
    });
    if (queued) _afterLocalWrite();
  }

  /// Archives a list: it leaves the cache at once (the server stops listing
  /// archived lists) and an `archiveList` op is queued. Its items stay cached
  /// so their own queued ops still sync. Archiving a list that has not reached
  /// the server yet queues behind its create.
  Future<void> archiveListOfflineFirst(String listId) async {
    await _db.transaction(() async {
      listId = resolveListId(listId);
      await (_db.delete(_db.listsTable)..where((t) => t.id.equals(listId)))
          .go();
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'archiveList',
        payload: {'listId': listId},
        idempotencyKey: 'archiveList:$listId:${_uuid.v4()}',
        entityType: 'list',
        entityId: listId,
      );
    });
    _afterLocalWrite();
  }

  /// Deletes a list and its items locally and queues a `deleteList` op. Every
  /// op still queued for the list is dropped with it: the server would only
  /// answer them with a 404. A list the server cannot have needs no request
  /// at all — dropping its queued create is the whole delete. A create that
  /// went out unanswered may have made the list: it stays, and the delete
  /// follows it under the temporary id.
  Future<void> deleteListOfflineFirst(String listId) async {
    var queue = false;
    await _db.transaction(() async {
      listId = resolveListId(listId);
      queue = !isLocalListId(listId);
      await (_db.delete(_db.listsTable)..where((t) => t.id.equals(listId)))
          .go();
      await _db.deleteItemsForList(listId);
      for (final op in await _queuedOpsForList(listId)) {
        if (op.type == 'createList') {
          if (!await dropCreateIfUnsent(_db, op)) queue = true;
          continue;
        }
        await _db.deleteOutboxOp(op.id);
      }
      if (!queue) return;
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'deleteList',
        payload: {'listId': listId},
        idempotencyKey: 'deleteList:$listId',
        entityType: 'list',
        entityId: listId,
      );
    });
    _itemsFetched.remove(listId);
    if (queue) _afterLocalWrite();
  }

  /// Schedules (or clears, with null) the list's household reminder through
  /// the outbox. Only the newest queued value is kept. The reminder is not a
  /// cached column, so screens read a queued value back with
  /// [queuedListReminder] until the server has it.
  Future<void> setListReminderOfflineFirst(
    String listId,
    DateTime? remindAt,
  ) async {
    await _db.transaction(() async {
      listId = resolveListId(listId);
      for (final op in await _db.getOutboxOpsByType('setListReminder')) {
        if (_decodePayload(op.payloadJson)?['listId'] == listId) {
          await _db.deleteOutboxOp(op.id);
        }
      }
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'setListReminder',
        payload: {
          'listId': listId,
          'remindAt': remindAt?.toUtc().toIso8601String(),
        },
        idempotencyKey: 'setListReminder:$listId:${_uuid.v4()}',
        entityType: 'list',
        entityId: listId,
      );
    });
    _afterLocalWrite();
  }

  /// The reminder value queued for [listId] and not yet synced, or null when
  /// none is queued. A queued clear comes back as `(remindAt: null)`.
  Future<({DateTime? remindAt})?> queuedListReminder(String listId) async {
    listId = resolveListId(listId);
    final ops = await _db.getOutboxOpsByType('setListReminder');
    for (final op in ops.reversed) {
      final payload = _decodePayload(op.payloadJson);
      if (payload?['listId'] != listId) continue;
      final raw = payload?['remindAt'];
      return (
        remindAt: raw is String ? DateTime.tryParse(raw)?.toLocal() : null,
      );
    }
    return null;
  }

  /// Checks off items from several lists at once (the shopping trip's "done"),
  /// through the same offline-first edit as a single check-off.
  Future<void> completeItemsOfflineFirst(
    Map<String, List<String>> itemIdsByList, {
    String? tickedByExpenseId,
  }) async {
    for (final entry in itemIdsByList.entries) {
      final listId = resolveListId(entry.key);
      final cached = {
        for (final row in await _db.getItemsByListOnce(listId)) row.id: row,
      };
      // A line made here may have synced since the caller read it.
      for (final itemId in entry.value.map(resolveItemId)) {
        final row = cached[itemId];
        if (row == null || row.checked) continue;
        // The receipt that ticked it (plans/072 thread 3): its expense's
        // id, local until that syncs.
        await updateItemOfflineFirst(
          listId,
          itemId,
          UpdateListItemRequest(
              checked: true, tickedByExpenseId: tickedByExpenseId),
        );
      }
    }
  }

  /// Refreshes the items of [listIds] with one request (the shopping trip's
  /// aggregate endpoint) and reconciles each list into the cache, so the trip
  /// can be read back from the cache offline. Lists not on the server yet are
  /// skipped; their cached rows are already complete.
  Future<void> refreshShoppingTrip(String groupId, List<String> listIds) async {
    final serverIds = listIds
        .map(resolveListId)
        .where((id) => !isLocalListId(id))
        .toList(growable: false);
    if (serverIds.isEmpty) return;
    final since = _db.moment;
    final asked = ++_asked;
    final Map<String, dynamic> result;
    try {
      result = await ResponseCacheInterceptor.liveOnly(
          () => _remote.getShoppingTrip(serverIds, groupId: groupId));
    } catch (e) {
      if (!_isNotFound(e)) _owedRefresh.addAll(serverIds);
      rethrow;
    }
    final rawLists = result['lists'];
    if (rawLists is! List) return;
    await _askReceiptInk();
    for (final raw in rawLists.whereType<Map>()) {
      final listId = raw['list_id'];
      final rawItems = raw['items'];
      if (listId is! String || !serverIds.contains(listId)) continue;
      final items = rawItems is List
          ? rawItems
              .whereType<Map>()
              .map((e) => ListItem.fromJson(e.cast<String, dynamic>()))
              .toList()
          : <ListItem>[];
      await _reconcileListItems(listId, items, since: since, asked: asked);
      _itemsFetched.add(listId);
    }
  }

  // ---------------------------------------------------------------------------
  // Outbox helpers for list ops
  // ---------------------------------------------------------------------------

  /// The queued (or dead-lettered) create of [listId], if it has one.
  Future<OutboxOp?> _queuedCreateList(String listId) async {
    if (!isLocalListId(listId)) return null;
    return (_db.select(_db.outboxOps)
          ..where(
              (t) => t.type.equals('createList') & t.entityId.equals(listId))
          ..limit(1))
        .getSingleOrNull();
  }

  /// Every queued op that targets [listId]: its create and all list-scoped
  /// ops whose payload names it.
  Future<List<OutboxOp>> _queuedOpsForList(String listId) async {
    final ops = await (_db.select(_db.outboxOps)
          ..where(
              (t) => t.type.isIn(const ['createList', ..._listScopedOpTypes])))
        .get();
    return ops.where((op) {
      if (op.entityId == listId) return true;
      final payload = _decodePayload(op.payloadJson);
      return payload?['listId'] == listId || payload?['tempId'] == listId;
    }).toList();
  }

  Future<void> _writeOutboxPayload(
    String opId,
    Map<String, dynamic> payload,
  ) async {
    await (_db.update(_db.outboxOps)..where((t) => t.id.equals(opId)))
        .write(OutboxOpsCompanion(payloadJson: Value(jsonEncode(payload))));
  }

  /// Called after a write has queued an op (always after its transaction).
  /// Production passes [_onLocalWrite], which only opens the sync session;
  /// without it (tests, direct constructions) the op drains right away.
  void _afterLocalWrite() {
    if (!_autoSync) return;
    final onLocalWrite = _onLocalWrite;
    if (onLocalWrite != null) {
      onLocalWrite();
    } else {
      unawaited(drainOutboxOnce());
    }
  }

  Future<void> drainOutboxOnce() async {
    if (_isDraining || _drainHolds > 0) {
      _drainRequested = true;
      return;
    }
    _isDraining = true;
    final done = Completer<void>();
    _activeDrain = done.future;
    try {
      _askPurchasePeerLinks();
      // A list held open for a while can queue more than one batch; the
      // flush on leaving it sends them all, not one batch per retry tick.
      // Bounded, since a batch of parked ops (a list still waiting for its
      // create) reads as full every time.
      var passes = 0;
      bool more;
      do {
        _drainRequested = false;
        more = await _drainPass();
      } while (_drainRequested || (more && ++passes < 8));
      for (final listId in {..._owedRefresh, ..._news.keys}) {
        await _refreshIfOwed(listId);
      }
      _unread.forEach(_readListsSoon);
    } finally {
      _isDraining = false;
      _activeDrain = null;
      done.complete();
    }
  }

  /// Sends just the queued list ops [where] selects, now, in queue order,
  /// whatever holds the outbox: what a server-only action needs first (a
  /// photo needs its item to exist on the server, a reminder is scheduled
  /// there). Waits for a drain already running. Failures stay queued like in
  /// any drain; callers check the outcome themselves.
  Future<void> sendQueuedOpsNow(bool Function(OutboxOp op) where) async {
    // Never alongside a drain, nor halfway through an undo that is
    // withdrawing queued ops ([_holdDrains]); both are short.
    while (_activeDrain != null || _drainHolds > 0) {
      await (_activeDrain ??
          Future<void>.delayed(const Duration(milliseconds: 5)));
    }
    if (_isDraining) return;
    _isDraining = true;
    final done = Completer<void>();
    _activeDrain = done.future;
    try {
      await _drainPass(where: where);
    } finally {
      _isDraining = false;
      _activeDrain = null;
      done.complete();
    }
    if (_drainRequested && _drainHolds == 0) unawaited(drainOutboxOnce());
  }

  /// Sends every queued change of [listId] now, after any drain already
  /// under way: what the server sums (Generate expense) must include them.
  Future<void> sendListOpsNow(String listId) => sendQueuedOpsNow(
      (op) => _decodePayload(op.payloadJson)?['listId'] == listId);

  /// Ops that change what the server sums for a list's cost summary.
  static const _sumOpTypes = {
    'createItem',
    'updateItem',
    'deleteItem',
    'addItemAmount',
    'clearItems',
    'restoreItem',
    _widgetRequestOp,
  };

  /// Whether a change to [listId]'s items (a home screen widget's included)
  /// has not reached the server, so its total there is not the one shown.
  Future<UnsentSumChanges> unsentSumChanges(String listId) async {
    var unsent = UnsentSumChanges.none;
    for (final op in await _db.select(_db.outboxOps).get()) {
      if (!_sumOpTypes.contains(op.type)) continue;
      if (_decodePayload(op.payloadJson)?['listId'] != listId) continue;
      if (op.attemptCount >= kOutboxMaxAttempts) return UnsentSumChanges.failed;
      unsent = UnsentSumChanges.queued;
    }
    return unsent;
  }

  /// Sends [itemId]'s create now if it is still queued (see
  /// [sendQueuedOpsNow]) and returns the id the item has afterwards: the
  /// server's once the create went through, [itemId] while it is still
  /// queued (offline, or the list itself is not on the server yet).
  Future<String> sendItemCreateNow(String itemId) async {
    final current = resolveItemId(itemId);
    await sendQueuedOpsNow((op) =>
        op.entityId == current &&
        (op.type == 'createItem' || op.type == 'addItemAmount'));
    return resolveItemId(current);
  }

  /// True while [itemId] has a create queued, i.e. the server does not have
  /// it yet.
  Future<bool> hasQueuedCreate(String itemId) async {
    final id = resolveItemId(itemId);
    final ops = await (_db.select(_db.outboxOps)
          ..where((t) =>
              t.entityId.equals(id) &
              t.type.isIn(const ['createItem', 'addItemAmount'])))
        .get();
    return ops.any((op) =>
        op.type == 'createItem' ||
        _decodePayload(op.payloadJson)?['tempId'] == id);
  }

  Future<bool> _drainPass({bool Function(OutboxOp op)? where}) async {
    await _askItemLinks();
    _widgetAddsQueued = {
      for (final op in await _db.getOutboxOpsByType(_widgetRequestOp)) op.id,
    };
    _addsQueued = {
      for (final op in await _db
          .getOutboxOpsByTypes(const ['createItem', 'addItemAmount']))
        if (_itemAddedBy(op.type, _decodePayload(op.payloadJson))
            case final id?)
          id,
    };
    _addsNotOnServer = {
      ..._widgetAddsQueued,
      for (final op in await _db.getFailedOutboxOps())
        if (_itemAddedBy(op.type, _decodePayload(op.payloadJson))
            case final id?)
          id,
    };
    // List CRUD drains in its own pass, BEFORE the advisory purchase
    // telemetry. The drainer stops a pass on the first transient failure
    // (to preserve per-entity ordering), so a recordPurchase op stuck on a
    // failing grocery endpoint used to sit at the head of the shared queue
    // and block every item add/update behind it for its whole retry cycle.
    //
    // A list created offline drains in the same pass as its items: the batch
    // is ordered by creation time, so `createList` always runs before the
    // item ops queued against its temporary id, and its sync rewrites their
    // payloads to the server id before the drainer re-reads them. Ops whose
    // list is still waiting (its create backed off or dead-lettered) are
    // parked by [_afterListSynced] instead of being sent to a list the server
    // does not have.
    final more = await OutboxDrainer(_db).drain<_QueuedListOp>(
      where: where,
      batch: OutboxBatch(take: _takeListOp, send: _sendListOps),
      prepare: _withholdUnsendableLinks,
      types: const [
        'createList',
        ..._listScopedOpTypes,
        'createProduct',
        'createShoppingLocation',
      ],
      handlers: {
        'createList': (op, payload) =>
            _syncCreateList(op.id, payload, op.idempotencyKey),
        for (final type in _batchedOpTypes)
          type: _afterListSynced((op, payload) async {
            if (await _heldForItemAdd(op, payload)) return;
            await _syncListOpAlone(op, payload);
          }),
        'updateList': _afterListSynced(_unlessListDeleted((op, payload) =>
            _syncUpdateList(op.id, payload, op.idempotencyKey))),
        'archiveList': _afterListSynced(_unlessListDeleted((op, payload) =>
            _syncArchiveList(op.id, payload, op.idempotencyKey))),
        'deleteList': _afterListSynced((op, payload) =>
            _syncDeleteList(op.id, payload, op.idempotencyKey)),
        'setListReminder': _afterListSynced(_unlessListDeleted((op, payload) =>
            _syncSetListReminder(op.id, payload, op.idempotencyKey))),
        'restoreItem': _afterListSynced(_unlessListDeleted((op, payload) =>
            _syncRestoreItem(op.id, payload, op.idempotencyKey))),
        'createProduct': (op, payload) =>
            _syncCreateProduct(op.id, payload, op.idempotencyKey),
        'createShoppingLocation': (op, payload) =>
            _syncCreateShoppingLocation(op.id, payload, op.idempotencyKey),
      },
      onSecondAnswer: (op) async {
        final id = _decodePayload(op.payloadJson)?['listId'] ?? op.entityId;
        if (id is! String) return;
        final listId = resolveListId(id);
        // Read when this drain ends ([_refreshIfOwed]).
        _owedRefresh.add(listId);
        if (op.entityType != 'list') return;
        final groupId = await _db.getListGroupId(listId);
        if (groupId == null) return;
        unawaited(_answers.readAgain(() => _refreshListsAnew(groupId)));
      },
    );
    if (where != null) return false;
    final morePurchases = await OutboxDrainer(_db).drain<_QueuedPurchases>(
      types: const ['recordPurchase'],
      limit: _maxPurchaseEvents,
      batch: OutboxBatch(
          take: _takePurchases,
          send: _sendPurchases,
          maxOps: _maxPurchaseEvents),
      handlers: {
        'recordPurchase': (op, payload) =>
            _syncRecordPurchase(op.id, payload, op.idempotencyKey),
      },
    );
    // After the purchases: a lesson may say what some of them were.
    final moreLessons = !morePurchases &&
        await OutboxDrainer(_db).drain<Never>(
          types: const [LearningService.outboxType],
          handlers: {
            LearningService.outboxType: (op, payload) async {
              await _groceryRepo?.sendLesson(payload,
                  idempotencyKey: op.idempotencyKey ?? op.id);
              await _db.deleteOutboxOp(op.id);
            },
          },
        );
    return more || morePurchases || moreLessons;
  }

  /// The outbox type of a home screen widget's queued request
  /// (`WidgetOpsRepository.outboxType`). A widget's item add is queued under
  /// its op id, which is also the id its optimistic row is shown under.
  static const _widgetRequestOp = 'widgetRequest';

  /// Items this pass must not send changes for, because the server does not
  /// have them: a home screen widget's queued add (its op id is the item's
  /// id) and an add that failed, before or during this pass.
  Set<String> _addsNotOnServer = {};

  /// Temporary ids of the items whose add was queued when the pass began. One
  /// that has landed since is in no payload any more.
  Set<String> _addsQueued = const {};

  /// Ids of the home screen widget requests queued when the pass began.
  Set<String> _widgetAddsQueued = const {};

  /// The temporary id of the item an op of [type] creates, if it creates one.
  static String? _itemAddedBy(String type, Map<String, dynamic>? payload) {
    if (type != 'createItem' && type != 'addItemAmount') return null;
    final tempId = payload?['tempId'];
    return tempId is String ? tempId : null;
  }

  /// Whether [op] changes an item the server does not have yet; sent now it
  /// would meet a 404 and take the item off the list. A reorder waits for the
  /// adds of all it names: the server skips ids it does not know, and the
  /// place a new line was dragged to would be lost.
  bool _waitsForItemAdd(OutboxOp op, Map<String, dynamic> payload) =>
      _addsNotOnServer.contains(payload['itemId']) ||
      op.type == 'reorderItems' &&
          _reordered(payload).any((id) =>
              _addsQueued.contains(id) || _widgetAddsQueued.contains(id));

  static Iterable<String> _reordered(Map<String, dynamic> payload) =>
      payload['itemIds'] is List
          ? (payload['itemIds'] as List).whereType<String>()
          : const [];

  /// Handles an op [_waitsForItemAdd] held back. Behind a widget's add it
  /// stays queued, costing no attempt, until the add lands and
  /// [applyServerItem] points it at the server id. Behind an add that failed
  /// for good it is parked with it (failed, with the add's error), so Retry
  /// sends both in order and nothing keeps the app draining meanwhile. A
  /// Retry of the add alone releases it once the add lands
  /// ([AppDatabase.rewriteOutboxPayloadIds]); discarding the add drops it.
  Future<bool> _heldForItemAdd(
      OutboxOp op, Map<String, dynamic> payload) async {
    if (!_waitsForItemAdd(op, payload)) return false;
    if (op.type == 'reorderItems') return _reorderHeld(op, payload);
    await holdOutboxOp(_db, op);
    final itemId = payload['itemId'];
    for (final add in await _db.getFailedOutboxOps()) {
      final added = add.type == _widgetRequestOp
          ? add.id
          : _itemAddedBy(add.type, _decodePayload(add.payloadJson));
      if (added != itemId) continue;
      await _db.markOutboxPermanentFailure(op.id,
          error: add.lastError ?? 'Sync failed.',
          threshold: kOutboxMaxAttempts);
      return true;
    }
    return _widgetAddsQueued.contains(itemId);
  }

  /// Holds a reorder while an add it names is still to be sent. One that
  /// failed for good holds nothing up: the other lines move without it.
  Future<bool> _reorderHeld(OutboxOp op, Map<String, dynamic> payload) async {
    final ids = _reordered(payload).toSet();
    for (final add in await _db.getOutboxOpsByTypes(
        const ['createItem', 'addItemAmount', _widgetRequestOp])) {
      final added = add.type == _widgetRequestOp
          ? add.id
          : _itemAddedBy(add.type, _decodePayload(add.payloadJson));
      if (!ids.contains(added) || outboxOpFailedForGood(add)) continue;
      await holdOutboxOp(_db, op);
      return true;
    }
    return false;
  }

  /// Wraps the handler of an op for one list so a 404 for a list a housemate
  /// deleted ends it (with the list and every op queued for it) instead of
  /// failing it for good.
  OutboxOpHandler _unlessListDeleted(OutboxOpHandler handler) {
    return (op, payload) async {
      try {
        await handler(op, payload);
      } catch (e) {
        final listId = payload['listId'];
        if (!_isNotFound(e) ||
            listId is! String ||
            !await _listIsGone(listId)) {
          rethrow;
        }
        await _db.transaction(() async {
          await _forgetDeletedList(listId);
          await _db.deleteOutboxOp(op.id);
        });
      }
    };
  }

  /// Takes a list a housemate deleted off this device, with its items and
  /// every op queued for it. Runs inside the caller's transaction.
  Future<void> _forgetDeletedList(String listId) async {
    await (_db.delete(_db.listsTable)..where((t) => t.id.equals(listId))).go();
    await _db.deleteItemsForList(listId);
    for (final op in await _queuedOpsForList(listId)) {
      await _db.deleteOutboxOp(op.id);
    }
    _itemsFetched.remove(listId);
  }

  /// Wraps the handler of an op that names a list in its payload so it is
  /// never sent while that list only exists on this device.
  ///
  /// * Its list synced earlier (a screen queued the op against the temporary
  ///   id after the switch): the op is pointed at the server id and sent.
  /// * Its list's create is still queued (backing off, or dead-lettered): the
  ///   op is left untouched and the pass moves on. It costs no attempt and
  ///   drains right behind the create once that goes through.
  /// * Its list's create is gone (discarded from the failed-changes sheet):
  ///   nothing can ever carry the op to the server, so it is dropped.
  OutboxOpHandler _afterListSynced(OutboxOpHandler handler) {
    return (op, payload) async {
      final listId = payload['listId'];
      if (listId is! String || !isLocalListId(listId)) {
        return handler(op, payload);
      }
      final serverId = _syncedListIds[listId] ?? _db.syncedIds[listId];
      if (serverId != null) {
        await _db.rewriteOutboxPayloadIds(oldId: listId, newId: serverId);
        await _db.rewriteOutboxEntityIds(oldId: listId, newId: serverId);
        return handler(op, {...payload, 'listId': serverId});
      }
      if (await _queuedCreateList(listId) == null) {
        await _db.deleteOutboxOp(op.id);
      } else {
        await holdOutboxOp(_db, op);
      }
    };
  }

  /// Sends a list created offline and moves everything local onto the server
  /// id in one transaction: the list row, its items, and every queued op that
  /// names the temporary id (payload and entity id). The ops behind it in the
  /// same drain pass then re-read their payload and target the server list.
  Future<void> _syncCreateList(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final tempId = payload['tempId'] as String?;
    final groupId = payload['groupId'] as String?;
    final name = payload['name'] as String?;
    if (tempId == null || groupId == null || name == null) {
      await _db.deleteOutboxOp(opId);
      return;
    }

    final created = await _remote.createList(
      CreateListRequest(
        groupId: groupId,
        name: name,
        type: payload['type'] as String? ?? 'shopping',
      ),
      idempotencyKey: idempotencyKey,
    );

    await _db.transaction(() async {
      // Gone without an answer: the change was discarded, the person signed
      // out, or another tab of the app sent it too and has already done all
      // of this. Nothing here is this answer's to change, and nothing says
      // the list should go from the server.
      if (await _db.getOutboxOpById(opId) == null) return;
      final local = await _listRow(tempId);
      await (_db.delete(_db.listsTable)..where((t) => t.id.equals(tempId)))
          .go();
      // No local row (but the op still queued) means the list was archived
      // before it synced: the queued archive follows, so don't show it again.
      if (local != null) {
        await _db.upsertListsRows([
          ListsTableCompanion(
            id: Value(created.id),
            groupId: Value(created.groupId),
            name: Value(local.name),
            type: Value(local.type),
            itemCount: Value(local.itemCount),
            itemPreviewJson: Value(local.itemPreviewJson),
            createdAt: Value(created.createdAt),
            updatedAt: Value(created.updatedAt),
          ),
        ]);
      }
      await (_db.update(_db.listItemsTable)
            ..where((t) => t.listId.equals(tempId)))
          .write(ListItemsTableCompanion(listId: Value(created.id)));
      await _db.rewriteOutboxPayloadIds(oldId: tempId, newId: created.id);
      await _db.rewriteOutboxEntityIds(oldId: tempId, newId: created.id);
      await _db.deleteOutboxOp(opId);

      if (local != null &&
          (local.name != created.name || local.type != created.type) &&
          !await _renameQueued(created, local)) {
        // Renamed while the create was in flight, too late to rewrite it.
        await _db.enqueueOutbox(
          id: _uuid.v4(),
          type: 'updateList',
          payload: {
            'listId': created.id,
            'name': local.name,
            'patch': {'name': local.name, 'type': local.type},
          },
          idempotencyKey: 'updateList:${created.id}:${_uuid.v4()}',
          entityType: 'list',
          entityId: created.id,
        );
      }
      await _patchListPreviewFromLocalItems(created.id);
      // Known from the moment this is written: whoever writes next, in the
      // transaction after this one, resolves to the new id.
      _db.noteSyncedId(tempId, created.id, also: _syncedListIds);
    });

    _syncedListIds[tempId] = created.id;
    SyncedListIds.remember(tempId, created.id);
    if (_owedListsRefresh.remove(groupId)) _readListsSoon(groupId);
    if (_itemsFetched.remove(tempId)) _itemsFetched.add(created.id);
    if (!_listIdChanges.isClosed) {
      _listIdChanges.add((from: tempId, to: created.id));
    }
    // The pass that ran this fetched its batch before any op enqueued above.
    _drainRequested = true;
  }

  /// Whether a queued `updateList` already brings [created] to [local]'s
  /// name and type: a rename made once the create may have landed is queued
  /// as its own update (updateListOfflineFirst), so the create needs no
  /// follow-up for it.
  Future<bool> _renameQueued(ItemList created, ListsTableData local) async {
    for (final op in await _db.getOutboxOpsByType('updateList')) {
      if (op.entityId != created.id) continue;
      final patch = _decodePayload(op.payloadJson)?['patch'];
      if (patch is! Map) continue;
      if ((patch['name'] ?? created.name) == local.name &&
          (patch['type'] ?? created.type) == local.type) {
        return true;
      }
    }
    return false;
  }

  Future<void> _syncUpdateList(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final listId = payload['listId'] as String?;
    final patch = payload['patch'];
    if (listId == null || patch is! Map) {
      await _db.deleteOutboxOp(opId);
      return;
    }
    // A v1.0.5 server sets the type to the body's, so a rename without one
    // erased it: every edit carries the type the list has, when it has one.
    // The cache holds only a type the server gave or a person picked: one
    // the app guessed would be stored for everyone (D-51).
    // Kept with the op, so a retry sends the same body under its key.
    var type = patch['type'] as String? ?? payload['keepType'] as String?;
    if (type == null) {
      final row = await _listRow(listId);
      if (row != null && row.type.isNotEmpty) {
        type = row.type;
        await _db.setOutboxPayload(opId, {...payload, 'keepType': type});
      }
    }
    // The cache already shows the edit; the response only confirms it.
    await _remote.updateList(
      listId,
      UpdateListRequest(name: patch['name'] as String?, type: type),
      idempotencyKey: idempotencyKey,
    );
    await _db.deleteOutboxOp(opId);
  }

  Future<void> _syncArchiveList(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final listId = payload['listId'] as String?;
    if (listId == null) {
      await _db.deleteOutboxOp(opId);
      return;
    }
    await _remote.archiveList(listId, idempotencyKey: idempotencyKey);
    await _db.transaction(() async {
      // Back on screen if a refusal had put it there before a Retry.
      await (_db.delete(_db.listsTable)..where((t) => t.id.equals(listId)))
          .go();
      await _db.deleteOutboxOp(opId);
    });
  }

  Future<void> _syncDeleteList(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final listId = payload['listId'] as String?;
    if (listId == null) {
      await _db.deleteOutboxOp(opId);
      return;
    }
    try {
      await _remote.deleteList(listId, idempotencyKey: idempotencyKey);
    } catch (e) {
      // Already gone (deleted on another device): that is what we wanted.
      if (!_isNotFound(e)) rethrow;
    }
    await _db.transaction(() async {
      // Back on screen if a refusal had put it there before a Retry.
      await deleteListLocal(listId);
      await _db.deleteOutboxOp(opId);
    });
  }

  Future<void> _syncSetListReminder(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final listId = payload['listId'] as String?;
    if (listId == null) {
      await _db.deleteOutboxOp(opId);
      return;
    }
    final raw = payload['remindAt'];
    await _remote.setListReminder(
      listId,
      raw is String ? DateTime.tryParse(raw) : null,
      idempotencyKey: idempotencyKey,
    );
    await _db.deleteOutboxOp(opId);
  }

  Future<void> _syncCreateProduct(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final request = payload['request'];
    if (request is! Map ||
        request['group_id'] is! String ||
        request['name'] is! String) {
      await _db.deleteOutboxOp(opId);
      return;
    }
    await _remote.createProduct(
      CreateProductRequest(
        groupId: request['group_id'] as String,
        name: request['name'] as String,
        barcode: request['barcode'] as String? ?? '',
        unit: request['unit'] as String? ?? '',
        storeId: request['store_id'] as String?,
        minStock: (request['min_stock'] as num?)?.toDouble() ?? 0,
        inStock: (request['in_stock'] as num?)?.toDouble() ?? 0,
      ),
      idempotencyKey: idempotencyKey,
    );
    await _db.deleteOutboxOp(opId);
  }

  Future<void> _syncCreateShoppingLocation(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final request = payload['request'];
    if (request is! Map ||
        request['group_id'] is! String ||
        request['name'] is! String) {
      await _db.deleteOutboxOp(opId);
      return;
    }
    await _remote.createShoppingLocation(
      CreateShoppingLocationRequest(
        groupId: request['group_id'] as String,
        name: request['name'] as String,
        sortOrder: (request['sort_order'] as num?)?.toInt() ?? 0,
      ),
      idempotencyKey: idempotencyKey,
    );
    await _db.deleteOutboxOp(opId);
  }

  static bool _isNotFound(Object error) {
    final cause = error is ApiException ? error.cause : error;
    return cause is DioException && cause.response?.statusCode == 404;
  }

  void _announceItemId(String from, String to) {
    _unsentItemIds.remove(from);
    if (from == to) return;
    _adoptedItemIds[from] = to;
    if (_itemIdChanges.isClosed) return;
    InkMakers.instance.moved(from, to);
    _itemIdChanges.add((from: from, to: to));
  }

  /// True for a 404 or 405: a server that predates the restore route (or no
  /// longer has the item at all).
  static bool _isMissingRoute(Object error) {
    final cause = error is ApiException ? error.cause : error;
    final status = cause is DioException ? cause.response?.statusCode : null;
    return status == 404 || status == 405;
  }

  /// Sets on [itemId], just put back by the restore [opId], what this person
  /// had set on it before it went ([_missedEdits]). Null with nothing to set.
  Future<ListItem?> _sendMissedEdit(
      String opId, String itemId, Map<String, dynamic> payload) async {
    final op = await _db.getOutboxOpById(opId);
    if (op == null || payload['patch'] is! Map) return null;
    final edit = _listOpFor(
        op.copyWith(type: 'updateItem', idempotencyKey: Value('$opId:edit')),
        payload);
    try {
      final edited = await edit?.sendAlone(_remote);
      _missedEdits.remove(itemId);
      return edited is ListItem ? edited : null;
    } catch (e) {
      // Deleted by a housemate since.
      if (!_isNotFound(e)) rethrow;
      return null;
    }
  }

  Future<void> _syncRestoreItem(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final listId = payload['listId'] as String?;
    final itemId = payload['itemId'] as String?;
    if (listId == null || itemId == null) {
      await _db.deleteOutboxOp(opId);
      return;
    }
    final local = await (_db.select(_db.listItemsTable)
          ..where((t) => t.id.equals(itemId)))
        .getSingleOrNull();
    final snapshot = payload['item'] is Map
        ? (payload['item'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final canonicalId =
        local?.canonicalItemId ?? snapshot['canonicalItemId'] as String?;

    ListItem server;
    try {
      server = await _remote.restoreItem(listId, itemId,
          idempotencyKey: idempotencyKey);
    } catch (error) {
      if (!_isMissingRoute(error)) rethrow;
      // An older server (self-hosted) without the restore route: put the row
      // back as a new item and move everything local onto its id.
      final name = snapshot['name'] as String? ?? local?.name;
      if (name == null) {
        await _db.deleteOutboxOp(opId);
        return;
      }
      server = await _remote.createItem(
        listId,
        CreateListItemRequest(
          name: name,
          quantity: (snapshot['quantity'] as num?)?.toDouble() ??
              local?.quantity ??
              1,
          unit: snapshot['unit'] as String? ?? local?.unit ?? '',
          note: snapshot['note'] as String? ?? '',
          priceCents: snapshot['priceCents'] as int? ?? local?.priceCents,
          canonicalItemId: canonicalId,
        ),
        idempotencyKey:
            idempotencyKey == null ? null : '$idempotencyKey:create',
      );
      if (snapshot['checked'] == true) {
        server = await _remote.updateItem(
          listId,
          server.id,
          const UpdateListItemRequest(checked: true),
          idempotencyKey:
              idempotencyKey == null ? null : '$idempotencyKey:check',
        );
      }
      final adopted = _withCanonicalItemId(server, canonicalId);
      await _db.transaction(() async {
        if (await _db.getOutboxOpById(opId) == null) return;
        await _db.deleteOutboxOp(opId);
        await _adoptServerItemId(itemId, adopted);
        await _patchListPreviewFromLocalItems(listId);
      });
      _announceItemId(itemId, server.id);
      return;
    }

    server = await _sendMissedEdit(opId, itemId, payload) ?? server;

    // Same id. Take the server's row (its updated_at is the base the next
    // edit is checked against) unless the row is gone again locally or has
    // its own edit queued behind this op.
    await _db.transaction(() async {
      if (await _db.getOutboxOpById(opId) == null) return;
      await _db.deleteOutboxOp(opId);
      if (await _itemRow(itemId) != null) {
        await _noteVersion(server);
        if (!await _hasQueuedOpFor(itemId)) {
          await _db.upsertListItemsRows(
              [_toListItemsRow(_withCanonicalItemId(server, canonicalId))]);
        } else if ((await _db.getOutboxOpsByType('reorderItems'))
            .every((op) => op.entityId != listId)) {
          await _setPosition(itemId, server.position);
        }
      }
      await _patchListPreviewFromLocalItems(listId);
    });
  }

  /// Swaps the optimistic row [tempId] for [server] and points queued ops at
  /// the server id. A row the user removed while its create was queued (a
  /// delete, a clear) is not brought back: the op that removed it is queued
  /// too, now aimed at the server id, and the server copy goes with it. One
  /// changed again since keeps those changes: they are still queued, and the
  /// server's copy is from before them. Runs inside the caller's transaction,
  /// once the ops the server answered have left the outbox.
  Future<void> _adoptServerItemId(String tempId, ListItem server,
      {bool keepPosition = false}) async {
    if (await _itemRow(tempId) != null) {
      await _db.replaceTempItemId(
        tempId: tempId,
        server: server,
        keepLocal: await _hasQueuedOpFor(tempId),
        keepPosition: keepPosition,
      );
    }
    await _db.rewriteOutboxPayloadIds(oldId: tempId, newId: server.id);
    await _db.rewriteOutboxEntityIds(oldId: tempId, newId: server.id);
    // A tick already counted as a purchase is still this line's, so unticking
    // and ticking it again counts once.
    await (_db.update(_db.purchaseHistoryTable)
          ..where((t) => t.listItemId.equals(tempId)))
        .write(PurchaseHistoryTableCompanion(listItemId: Value(server.id)));
    // Known from the moment this is written: whoever writes next, in the
    // transaction after this one, resolves to the new id.
    if (tempId != server.id) {
      _db.noteSyncedId(tempId, server.id, also: _adoptedItemIds);
    }
  }

  /// Op types that travel together in one [ListService.sendListOps] request.
  static const Set<String> _batchedOpTypes = {
    'createItem',
    'updateItem',
    'deleteItem',
    'addItemAmount',
    'clearItems',
    'reorderItems',
  };

  /// False once the server turned out to predate `POST /lists/ops`: ops go
  /// one request each from then on.
  bool _listOpsBatchSupported = true;

  /// Whether the server takes the grocery link on an added amount, null until
  /// it answered one this run. False once it refused one (a v1.0.5 server
  /// decodes bodies strictly): adds go without it from then on.
  bool? _addAmountTakesLink;

  /// Asks whether the server takes what a line is for (`item_links` in
  /// /oauth/providers, plans/072 threads): null when it could not be asked.
  /// Set by [listRepositoryProvider]; without it no link is sent.
  Future<bool?> Function()? itemLinksLookup;

  /// True once the server said it takes links. Asked at each drain until
  /// then: an older server refuses the fields, and with them the write.
  bool _itemLinks = false;

  /// Whether the server keeps which receipt ticked a line (`receipt_ink`,
  /// plans/072 thread 3). Set by [listRepositoryProvider]; without it the
  /// receipt stays on the device.
  Future<bool?> Function()? receiptInkLookup;
  bool _receiptInk = false;

  /// A meal or chore made on this device ([oldId]) has synced as [newId]:
  /// the lines for it point at the new id, and those already on the server
  /// without the link get it through a queued edit (dropped at the drain by
  /// a server that does not take links). Called by the meal plan, chore and
  /// finance repositories right after they rewrite their queued ops (for
  /// the expense whose receipt ticked a line, plans/072 thread 3).
  static Future<void> adoptLinkTarget(
    AppDatabase db, {
    required String oldId,
    required String newId,
  }) =>
      // One step: a line's own create may sync beside it and change its id.
      db.transaction(() async {
        final lines =
            await db.adoptListItemLinkTarget(oldId: oldId, newId: newId);
        for (final line in lines) {
          await _enqueueLink(db,
              listId: line.listId,
              itemId: line.itemId,
              patch: {line.field: newId});
        }
      });

  static Future<void> _enqueueLink(
    AppDatabase db, {
    required String listId,
    required String itemId,
    required Map<String, String> patch,
  }) =>
      db.enqueueOutbox(
        id: const Uuid().v4(),
        type: 'updateItem',
        payload: {'listId': listId, 'itemId': itemId, 'patch': patch},
        idempotencyKey: 'updateItem:$itemId:link:${patch.values.join('+')}',
        entityType: 'listItem',
        entityId: itemId,
      );

  /// Lines whose add goes out without a link the server could know, because
  /// it had not said that it takes links, and ticks that go without their
  /// receipt because it had not said that it keeps those.
  final Set<String> _linksUntold = {}, _receiptsUntold = {};

  /// The server takes links, or receipts, after all: it is told [untold].
  Future<void> _tellLinks(Set<String> untold) => _db.transaction(() async {
        for (final id in untold.map(resolveItemId)) {
          final row = await (_db.select(_db.listItemsTable)
                ..where((t) => t.id.equals(id)))
              .getSingleOrNull();
          if (row == null) continue;
          final patch = {
            if (identical(untold, _receiptsUntold)) ...{
              if (row.tickedByExpenseId case final receipt?
                  when await _serverMayKnow(receipt))
                'ticked_by_expense_id': receipt,
            } else ...{
              if (row.forMealPlanId case final meal? when isApiUuid(meal))
                'for_meal_plan_id': meal,
              if (row.forChoreId case final chore? when isApiUuid(chore))
                'for_chore_id': chore,
            },
          };
          if (patch.isEmpty) continue;
          await _enqueueLink(_db, listId: row.listId, itemId: id, patch: patch);
        }
        untold.clear();
      });

  /// An expense saved on this device has an id shaped like the server's: it
  /// is still local while its create is queued.
  Future<bool> _serverMayKnow(String expenseId) async =>
      isApiUuid(expenseId) &&
      await _db.pendingOpCountForEntity('createExpense', expenseId) == 0;

  /// Once a pass knows its ops and before it sends any (done sooner, a line
  /// queued in between went out naming an expense only this device knew, and
  /// lost its receipt): a link a queued op cannot send now (its
  /// meal or chore exists only on this device, or the server does not take
  /// links) comes off the op for good while the op has never gone out, so
  /// its body never changes under its idempotency key. The line keeps the
  /// link on the device; [adoptLinkTarget] tells the server once the meal or
  /// chore syncs, [_tellLinks] once the server says it takes links.
  ///
  /// One transaction: a meal or chore syncing beside this pass puts its new
  /// id in these ops, which writing back an older read would undo.
  Future<void> _withholdUnsendableLinks() => _db.transaction(() async {
        bool withhold(Map from, List<String> keys, String? itemId) {
          var changed = false;
          for (final key in keys) {
            final value = from[key];
            if (value == null) continue;
            final known = isApiUuid(value as String?);
            if (_itemLinks && known) continue;
            if (known && itemId != null) _linksUntold.add(itemId);
            from.remove(key);
            changed = true;
          }
          return changed;
        }

        for (final op in await _db
            .getOutboxOpsByTypes(const ['createItem', 'addItemAmount'])) {
          if (op.sent) continue;
          final payload = _decodePayload(op.payloadJson);
          if (payload == null) continue;
          if (withhold(
              payload, const ['forMealPlanId', 'forChoreId'], op.entityId)) {
            await _db.setOutboxPayload(op.id, payload);
          }
        }
        for (final op in await _db.getOutboxOpsByType('updateItem')) {
          if (op.sent) continue;
          final payload = _decodePayload(op.payloadJson);
          final patch = payload?['patch'];
          if (patch is! Map) continue;
          var changed = withhold(
              patch, const ['for_meal_plan_id', 'for_chore_id'], op.entityId);
          // A tick's receipt (plans/072 thread 3), the same way.
          if (patch['ticked_by_expense_id'] case final String receipt) {
            final known = await _serverMayKnow(receipt);
            if (!known || !_receiptInk) {
              if (known && op.entityId != null) {
                _receiptsUntold.add(op.entityId!);
              }
              patch.remove('ticked_by_expense_id');
              changed = true;
            }
          }
          if (changed) await _db.setOutboxPayload(op.id, payload!);
        }
      });

  Future<void> _askItemLinks() async {
    final lookup = itemLinksLookup;
    if (lookup != null && !_itemLinks) {
      try {
        _itemLinks = await lookup() == true;
      } catch (_) {
        // Unknown: links wait on the device, the lines go out without them.
      }
      if (_itemLinks && _linksUntold.isNotEmpty) await _tellLinks(_linksUntold);
    }
    final receipts = receiptInkLookup;
    if (receipts != null && !_receiptInk) {
      try {
        _receiptInk = await receipts() == true;
      } catch (_) {
        // Unknown: the receipt waits on the device, the tick goes without.
      }
      if (_receiptInk && _receiptsUntold.isNotEmpty) {
        await _tellLinks(_receiptsUntold);
      }
    }
  }

  /// The links of a queued op as they may go out now: server ids only (a
  /// meal or chore made on this device is linked once its create syncs, by
  /// [adoptLinkTarget]), and only to a server that takes them.
  /// [_withholdUnsendableLinks] has already taken off what cannot go, so the
  /// key ([key], kept) always meets the body it was first sent with: one
  /// already [sent] goes again as it was, whatever the server says now.
  ({String? meal, String? chore, String? key}) _linksToSend(
      Object? meal, Object? chore, String? key,
      {required bool sent}) {
    bool sends(Object? id) =>
        (_itemLinks || sent) && id is String && isApiUuid(id);
    return (
      meal: sends(meal) ? meal as String : null,
      chore: sends(chore) ? chore as String : null,
      key: key,
    );
  }

  /// [op] as the request that sends it, or null when its payload lacks what
  /// that request needs.
  ListOp? _listOpFor(OutboxOp op, Map<String, dynamic> payload) {
    final listId = payload['listId'];
    if (listId is! String) return null;
    final key = op.idempotencyKey;
    switch (op.type) {
      case 'createItem':
        final name = payload['name'];
        if (payload['tempId'] is! String || name is! String) return null;
        final links = _linksToSend(
            payload['forMealPlanId'], payload['forChoreId'], key,
            sent: op.sent);
        return ListOp.createItem(
          listId,
          CreateListItemRequest(
            name: name,
            quantity: (payload['quantity'] as num?)?.toDouble() ?? 1,
            unit: payload['unit'] as String? ?? '',
            note: payload['note'] as String? ?? '',
            priceCents: payload['priceCents'] as int?,
            canonicalItemId: payload['canonicalItemId'] as String?,
            forMealPlanId: links.meal,
            forChoreId: links.chore,
          ),
          idempotencyKey: links.key,
        );
      case 'updateItem':
        final itemId = payload['itemId'];
        final patch = payload['patch'];
        if (itemId is! String || patch is! Map) return null;
        final links = _linksToSend(
            patch['for_meal_plan_id'], patch['for_chore_id'], key,
            sent: op.sent);
        final receipt = switch (patch['ticked_by_expense_id']) {
          final String id when (_receiptInk || op.sent) && isApiUuid(id) => id,
          _ => null,
        };
        // A change of nothing but links goes nowhere a server cannot take
        // them: the line stays as it is there.
        if (patch.keys.every((k) =>
                k == 'for_meal_plan_id' ||
                k == 'for_chore_id' ||
                k == 'ticked_by_expense_id') &&
            links.meal == null &&
            links.chore == null &&
            receipt == null) {
          return null;
        }
        return ListOp.updateItem(
          listId,
          itemId,
          UpdateListItemRequest(
            name: patch['name'] as String?,
            quantity: (patch['quantity'] as num?)?.toDouble(),
            unit: patch['unit'] as String?,
            note: patch['note'] as String?,
            priceCents:
                patch['price_cents'] as int? ?? patch['priceCents'] as int?,
            checked: patch['checked'] as bool?,
            position: patch['position'] as int?,
            expectedUpdatedAt: payload['expectedUpdatedAt'] as String?,
            forMealPlanId: links.meal,
            forChoreId: links.chore,
            tickedByExpenseId: receipt,
          ),
          idempotencyKey: links.key,
        );
      case 'deleteItem':
        final itemId = payload['itemId'];
        if (itemId is! String) return null;
        return ListOp.deleteItem(listId, itemId, idempotencyKey: key);
      case 'addItemAmount':
        final name = payload['name'];
        final amount = (payload['amount'] as num?)?.toDouble();
        if (name is! String || amount == null) return null;
        final link = payload['canonicalItemId'] as String?;
        final unlinked = isApiUuid(link) && _addAmountTakesLink == false;
        final links = _linksToSend(
            payload['forMealPlanId'],
            payload['forChoreId'],
            unlinked && key != null ? '$key:unlinked' : key,
            sent: op.sent);
        return ListOp.addItemAmount(
          listId,
          AddListItemAmountRequest(
            name: name,
            amount: amount,
            unit: payload['unit'] as String? ?? '',
            note: payload['note'] as String? ?? '',
            canonicalItemId: unlinked ? null : link,
            forMealPlanId: links.meal,
            forChoreId: links.chore,
          ),
          // The older server keeps its refusal under the key and refuses the
          // key for another body.
          idempotencyKey: links.key,
        );
      case 'clearItems':
        return ListOp.clearItems(listId,
            onlyChecked: payload['onlyChecked'] as bool? ?? false,
            idempotencyKey: key);
      case 'reorderItems':
        final rawIds = payload['itemIds'];
        if (rawIds is! List) return null;
        return ListOp.reorderItems(
          listId,
          ReorderItemsRequest(
              itemIds: rawIds.map((e) => e.toString()).toList()),
          idempotencyKey: key,
        );
    }
    return null;
  }

  /// What [op] adds to the request a drain pass is gathering (see
  /// [OutboxBatch.take]), or null when it has to wait for that request: it
  /// targets an item created in it, under a temporary id the server only
  /// learns from the answer. Ops on a list that only exists on this device go
  /// through [_afterListSynced].
  _QueuedListOp? _takeListOp(
      OutboxOp op, Map<String, dynamic> payload, List<_QueuedListOp> gathered) {
    if (!_batchedOpTypes.contains(op.type)) return null;
    if (_waitsForItemAdd(op, payload)) return null;
    if (gathered.any(_asksWhetherAddsTakeLinks)) return null;
    final listId = payload['listId'];
    if (listId is! String || isLocalListId(listId)) return null;
    final request = _listOpFor(op, payload);
    if (request == null) return null;
    final itemIds = payload['itemIds'];
    for (final earlier in gathered) {
      final tempId = earlier.payload['tempId'];
      if (tempId is! String) continue;
      if (op.entityId == tempId ||
          payload['itemId'] == tempId ||
          (itemIds is List && itemIds.contains(tempId))) {
        return null;
      }
    }
    return (op: op, payload: payload, request: request);
  }

  /// The handler of a list item op sent on its own (see [_takeListOp]).
  Future<void> _syncListOpAlone(
      OutboxOp op, Map<String, dynamic> payload) async {
    final request = _listOpFor(op, payload);
    if (request == null) {
      await _db.deleteOutboxOp(op.id);
      return;
    }
    final errors =
        await _sendListOps([(op: op, payload: payload, request: request)]);
    final error = errors.firstOrNull;
    if (error != null) Error.throwWithStackTrace(error, StackTrace.current);
  }

  /// Sends [ops] in one request and stores what went through (see
  /// [OutboxBatch.send]).
  Future<List<Object?>> _sendListOps(List<_QueuedListOp> ops) async {
    ops = List.of(ops);
    final asked = _asked;
    final outcomes =
        List.of(await _sendListOpRequests([for (final op in ops) op.request]));
    await _settleAddLinks(ops, outcomes);
    await _storeListOpOutcomes(ops, outcomes, asked: asked);
    // The server stops at an op to retry later: the ops after it have no
    // answer and stay queued as they are.
    final errors = [for (final outcome in outcomes) outcome.error];
    for (var i = 0; i < errors.length; i++) {
      if (errors[i] == null) continue;
      final added = _itemAddedBy(ops[i].op.type, ops[i].payload);
      if (added != null) _addsNotOnServer.add(added);
    }
    await _mergeDisjointEdits(ops, errors);
    await _dropOpsOfDeletedLists(ops, errors);
    return errors;
  }

  /// [requests] in one request, or one request each on a server without
  /// the batch route.
  Future<List<ListOpOutcome>> _sendListOpRequests(List<ListOp> requests) async {
    if (_listOpsBatchSupported) {
      try {
        return await _remote.sendListOps(requests);
      } catch (error) {
        if (!_isMissingRoute(error)) rethrow;
        _listOpsBatchSupported = false;
      }
    }
    return sendListOpsOneByOne(_remote, requests);
  }

  /// An added amount carrying its grocery link before the server answered
  /// one this run. It ends its request (see [_takeListOp]), so that when the
  /// server refuses the link it goes again before anything queued after it.
  bool _asksWhetherAddsTakeLinks(_QueuedListOp queued) =>
      _addAmountTakesLink == null &&
      queued.op.type == 'addItemAmount' &&
      queued.request.body?['canonical_item_id'] != null;

  /// Learns from the linked adds in [ops] whether the server takes the link.
  /// An add it refused over its link (a v1.0.5 server applies nothing) goes
  /// again at once without it, in its place in [ops] and [outcomes].
  Future<void> _settleAddLinks(
      List<_QueuedListOp> ops, List<ListOpOutcome> outcomes) async {
    for (var i = 0; i < outcomes.length; i++) {
      final queued = ops[i];
      if (queued.op.type != 'addItemAmount' ||
          queued.request.body?['canonical_item_id'] == null) {
        continue;
      }
      final error = outcomes[i].error;
      if (error == null) {
        _addAmountTakesLink = true;
        continue;
      }
      if (error is! ApiException ||
          error.cause == null ||
          !refusedUnknownField(error.cause!)) {
        continue;
      }
      _addAmountTakesLink = false;
      final unlinked = _listOpFor(queued.op, queued.payload)!;
      ops[i] = (op: queued.op, payload: queued.payload, request: unlinked);
      try {
        outcomes[i] = (await _sendListOpRequests([unlinked])).single;
      } catch (error) {
        outcomes[i] = (value: null, error: error);
      }
    }
  }

  /// A housemate changed an item while this device's edit of it waited, so
  /// the server answered the edit 409 with its current row. When they left
  /// every field this edit sets alone (or set it to the same value), the two
  /// do not conflict: the device takes their row, keeps its own fields, and
  /// sends the edit again on top of that version. Only a field changed two
  /// ways stays an error, for the person to settle in the conflict sheet.
  ///
  /// Fields a later queued edit of the item sets are left to that edit, so an
  /// older value never goes out after a newer one. An edit queued before
  /// `base` was recorded keeps asking, as it always did.
  Future<void> _mergeDisjointEdits(
      List<_QueuedListOp> ops, List<Object?> errors) async {
    for (var i = 0; i < errors.length; i++) {
      final error = errors[i];
      final queued = ops[i];
      if (error == null || queued.op.type != 'updateItem') continue;
      if (classifyOutboxError(error) != OutboxErrorDisposition.conflict) {
        continue;
      }
      final current = _conflictCurrent(error);
      final patch = queued.payload['patch'];
      final base = queued.payload['base'];
      final itemId = queued.payload['itemId'];
      if (current == null ||
          patch is! Map ||
          base is! Map ||
          itemId is! String) {
        continue;
      }
      final later = <String>{
        for (var j = i + 1; j < ops.length; j++)
          if (ops[j].op.type == 'updateItem' &&
              ops[j].payload['itemId'] == itemId)
            ...((ops[j].payload['patch'] as Map?)?.keys.cast<String>() ??
                const <String>[]),
        for (final op in await _queuedEditsOf(itemId))
          if (op.id != queued.op.id)
            ...((_decodePayload(op.payloadJson)?['patch'] as Map?)
                    ?.keys
                    .cast<String>() ??
                const <String>[]),
      };
      // What a later edit of ours sets anyway is no clash; the server may have
      // that one already, its answer lost.
      final clash = patch.keys.cast<String>().any((field) =>
          !later.contains(field) &&
          !_sameFieldValue(field, current[field], base[field]) &&
          !_sameFieldValue(field, current[field], patch[field]));
      if (clash) continue;

      final remaining = <String, dynamic>{
        for (final entry in patch.entries)
          if (!later.contains(entry.key) &&
              !_sameFieldValue(
                  entry.key as String, current[entry.key], entry.value))
            entry.key as String: entry.value,
      };
      final serverVersion = current['updated_at'] as String?;
      await _db.transaction(() async {
        final row = await (_db.select(_db.listItemsTable)
              ..where((t) => t.id.equals(itemId)))
            .getSingleOrNull();
        final theirs = ListItem.fromJson(current);
        if (row != null && _isOlder(theirs, row)) {
          // A later op of ours was answered since, with more on the line than
          // this copy has: the read brings all of it.
          _owedRefresh.add(row.listId);
        } else if (row != null) {
          await _db.upsertListItemsRows([
            _toListItemsRow(_withLocalFields(
                theirs,
                _toListItem(row),
                {
                  ...patch.keys.cast<String>(),
                  ...later,
                  // More of it was added here since.
                  if (await _db.pendingOpCountForEntity(
                          'addItemAmount', itemId) >
                      0)
                    'quantity',
                },
                keepVersion: remaining.isNotEmpty || later.isNotEmpty))
          ]);
          await _noteVersion(theirs);
          await _patchListPreviewFromLocalItems(row.listId);
        }
        if (remaining.isEmpty || serverVersion == null) {
          await _db.deleteOutboxOp(queued.op.id);
          return;
        }
        await (_db.update(_db.outboxOps)
              ..where((t) => t.id.equals(queued.op.id)))
            .write(OutboxOpsCompanion(
          payloadJson: Value(jsonEncode({
            ...queued.payload,
            'patch': remaining,
            'expectedUpdatedAt': serverVersion,
            'base': {for (final field in remaining.keys) field: current[field]},
          })),
          // The server answers the old key with its 409 again.
          idempotencyKey: Value('merge:${queued.op.id}:$serverVersion'),
        ));
      });
      errors[i] = null;
      _drainRequested = true;
    }
  }

  /// The item changes among [ops] that lay over the server's copy of their
  /// item (see [outboxChangeShows]): every change on its way, and every
  /// change to an item added on this device, which has no server copy. A
  /// refused edit or delete of a server item waits in the sync sheet, and
  /// the item shows as the server holds it.
  static Iterable<OutboxOp> _shownItemOps(List<OutboxOp> ops) {
    final madeHere = {
      for (final op in ops)
        _itemAddedBy(op.type, _decodePayload(op.payloadJson))
    };
    return ops.where((op) =>
        op.entityId != null &&
        outboxChangeShows(op, madeHere: madeHere.contains(op.entityId)));
  }

  /// The server's row in a 409 answer, or null.
  static Map<String, dynamic>? _conflictCurrent(Object error) {
    final cause = error is ApiException ? error.cause : error;
    if (cause is! DioException) return null;
    final data = cause.response?.data;
    final current = data is Map ? data['current'] : null;
    return current is Map ? current.cast<String, dynamic>() : null;
  }

  /// Whether an edit still on its way sets [itemId]'s quantity.
  Future<bool> _setsQuantity(String itemId) async {
    for (final op in await _queuedEditsOf(itemId)) {
      if (outboxOpFailedForGood(op)) continue;
      final patch = _decodePayload(op.payloadJson)?['patch'];
      if (patch is Map && patch.containsKey('quantity')) return true;
    }
    return false;
  }

  Future<List<OutboxOp>> _queuedEditsOf(String itemId) => (_db
          .select(_db.outboxOps)
        ..where((t) => t.type.equals('updateItem') & t.entityId.equals(itemId)))
      .get();

  /// An item's editable fields as the API names them.
  static Map<String, Object?> _itemFields(ListItem item) => {
        'name': item.name,
        'quantity': item.quantity,
        'unit': item.unit,
        'note': item.note,
        'price_cents': item.priceCents,
        'checked': item.checked,
        'position': item.position,
      };

  /// Whether two values of [field] are the same: numbers by value, and an
  /// empty note or unit the same as none.
  static bool _sameFieldValue(String field, Object? a, Object? b) {
    if (a is num && b is num) return a == b;
    if (field == 'note' || field == 'unit') {
      return (a as String? ?? '') == (b as String? ?? '');
    }
    return a == b;
  }

  /// [theirs] with [fields] taken from [mine]: a housemate's row with the
  /// fields this device has edited and not yet synced. With [keepVersion] it
  /// keeps [mine]'s version, so the next edit still chains onto the queued
  /// ones; else it carries the newer of the two.
  static ListItem _withLocalFields(
      ListItem theirs, ListItem mine, Set<String> fields,
      {bool keepVersion = true}) {
    final ownName = fields.contains('name');
    return ListItem(
      id: mine.id,
      listId: mine.listId,
      name: ownName ? mine.name : theirs.name,
      quantity: fields.contains('quantity') ? mine.quantity : theirs.quantity,
      unit: fields.contains('unit') ? mine.unit : theirs.unit,
      note: fields.contains('note') ? mine.note : theirs.note,
      priceCents:
          fields.contains('price_cents') ? mine.priceCents : theirs.priceCents,
      checked: fields.contains('checked') ? mine.checked : theirs.checked,
      position: fields.contains('position') ? mine.position : theirs.position,
      // A link this device found stays only on the same words: a rename
      // drops the old words' link on the server.
      canonicalItemId: ownName
          ? mine.canonicalItemId
          : theirs.canonicalItemId ??
              (_sameItemWords(theirs.name, mine.name)
                  ? mine.canonicalItemId
                  : null),
      claimedBy: theirs.claimedBy,
      addedBy: mine.addedBy ?? theirs.addedBy,
      // A link the server does not hold yet (its meal or chore is still
      // queued, or the server predates links) stays.
      forMealPlanId: theirs.forMealPlanId ?? mine.forMealPlanId,
      forChoreId: theirs.forChoreId ?? mine.forChoreId,
      tickedByExpenseId: fields.contains('checked')
          ? mine.tickedByExpenseId
          : theirs.tickedByExpenseId ??
              (theirs.checked && mine.checked ? mine.tickedByExpenseId : null),
      generatedExpenseId: theirs.generatedExpenseId,
      createdAt: mine.createdAt,
      updatedAt: keepVersion || theirs.updatedAt.isBefore(mine.updatedAt)
          ? mine.updatedAt
          : theirs.updatedAt,
    );
  }

  /// Whether two item names are the same words, ignoring case and spacing,
  /// as the server's sameItemWords: a rename to other words drops the link.
  static bool _sameItemWords(String a, String b) =>
      _itemWords(a) == _itemWords(b);

  static String _itemWords(String name) =>
      name.trim().split(RegExp(r'\s+')).join(' ').toLowerCase();

  /// A housemate deleted what these ops were for: the server answers each
  /// with a 404, and retrying cannot help. When the list itself is gone, its
  /// ops leave the outbox and the list leaves this device. When the list is
  /// there but an item is not (deleted, or ticked and cleared), an edit or
  /// delete of that item has nothing left to change: the op leaves the outbox
  /// and the row leaves this device. Their errors become successes in
  /// [errors] so the pass goes on.
  Future<void> _dropOpsOfDeletedLists(
      List<_QueuedListOp> ops, List<Object?> errors) async {
    final asked = <String, bool>{};
    final unsaid = <String, Object>{};
    for (var i = 0; i < errors.length; i++) {
      final error = errors[i];
      if (error == null || !_isNotFound(error)) continue;
      final listId = ops[i].payload['listId'] as String;
      if (!asked.containsKey(listId) && !unsaid.containsKey(listId)) {
        try {
          asked[listId] = await _listIsGone(listId);
        } catch (e) {
          unsaid[listId] = e;
        }
      }
      if (unsaid[listId] case final e?) errors[i] = e;
    }
    final gone = {
      for (final e in asked.entries)
        if (e.value == true) e.key
    };
    final goneItemOps = <int>[
      for (var i = 0; i < errors.length; i++)
        if (errors[i] != null &&
            _isNotFound(errors[i]!) &&
            asked[ops[i].payload['listId']] == false &&
            _itemOpTypes.contains(ops[i].op.type) &&
            ops[i].payload['itemId'] is String)
          i,
    ];
    if (gone.isEmpty && goneItemOps.isEmpty) return;
    await _db.transaction(() async {
      for (final listId in gone) {
        await _forgetDeletedList(listId);
      }
      final restores = {
        for (final op in await _db.getOutboxOpsByType('restoreItem'))
          op.entityId!: op,
      };
      for (final i in goneItemOps) {
        final (:op, :payload, request: _) = ops[i];
        await _db.deleteOutboxOp(op.id);
        final patch = payload['patch'];
        if (patch is! Map) continue;
        final itemId = payload['itemId'] as String;
        (_missedEdits[itemId] ??= {}).addAll(patch.cast<String, dynamic>());
        // An undo is putting the line back already: the edit goes after it.
        final restore = restores[itemId];
        if (restore == null) continue;
        await _db.setOutboxPayload(restore.id, {
          ..._decodePayload(restore.payloadJson)!,
          'patch': _missedEdits[itemId],
        });
      }
      await _db.deleteListItemsByIds([
        for (final i in goneItemOps)
          if (!restores.containsKey(ops[i].payload['itemId']))
            ops[i].payload['itemId'] as String,
      ]);
    });
    for (var i = 0; i < errors.length; i++) {
      if (gone.contains(ops[i].payload['listId'])) errors[i] = null;
    }
    for (final i in goneItemOps) {
      errors[i] = null;
    }
  }

  /// What this person's edits set on lines that were deleted by the time they
  /// got there (404), by item id. The server's deleted copy does not have it,
  /// so an undo that puts the line back sends it along
  /// ([_syncRestoreItem]). In memory, like the undo history.
  final Map<String, Map<String, dynamic>> _missedEdits = {};

  /// The ops that change one existing item, named by `itemId`.
  static const Set<String> _itemOpTypes = {'updateItem', 'deleteItem'};

  /// True when the server answers [listId] with a 404, false when it has it.
  /// Throws when it could not say: the op that asks is then tried again later,
  /// instead of failing for good on a 404 nobody could explain.
  Future<bool> _listIsGone(String listId) async {
    try {
      await _remote.getList(listId);
      return false;
    } catch (e) {
      if (_isNotFound(e)) return true;
      rethrow;
    }
  }

  /// Keeps what the server accepted of [ops], in one transaction, so a
  /// screen redraws once per request rather than once per op: items created
  /// move to their server ids, edited items take the server's row, the ops
  /// leave the outbox, and each list's card preview is patched once. Then
  /// announces the new item ids.
  Future<void> _storeListOpOutcomes(
      List<_QueuedListOp> ops, List<ListOpOutcome> outcomes,
      {required int asked}) async {
    final done = [
      for (var i = 0; i < outcomes.length; i++)
        if (outcomes[i].error == null) (op: ops[i], value: outcomes[i].value),
    ];
    if (done.isEmpty) return;
    final adopted = <ListItemIdChange>[
      for (final d in done)
        if ((d.op.payload['tempId'], d.value)
            case (final String from, final ListItem created))
          (from: from, to: created.id),
    ];
    final listIds = {
      for (final d in done) d.op.payload['listId'] as String,
    };
    await _db.transaction(() async {
      // An op no longer queued was dropped while its request was on the way:
      // its list was deleted here, the person signed out, or another tab of
      // the app sent it too and has stored the answer. What is on the device
      // now is newer than this answer.
      final queued = {
        for (final op in await (_db.select(_db.outboxOps)
              ..where((t) => t.id.isIn([for (final d in done) d.op.op.id])))
            .get())
          op.id,
      };
      done.removeWhere((d) => !queued.contains(d.op.op.id));
      if (done.isEmpty) return;
      // First, so what is left queued for an item is newer than its answer.
      await _db.deleteOutboxOps([for (final d in done) d.op.op.id]);

      final reordered = {
        for (final d in done)
          if (d.op.op.type == 'reorderItems') d.op.payload['listId'],
        for (final op in await _db.getOutboxOpsByType('reorderItems'))
          op.entityId,
      };
      // The last answer about each item, to store.
      final answers = <String, ListItem>{};
      for (final d in done) {
        final value = d.value;
        if (value is! ListItem) continue;
        final tempId = d.op.payload['tempId'];
        if (tempId is String) {
          await _adoptServerItemId(tempId, value,
              keepPosition: reordered.contains(value.listId));
        }
        // Answered on a second try, with what the first one made of it: a
        // housemate may have changed or deleted it since.
        if (d.op.op.sent) _owedRefresh.add(value.listId);
        // (An item just made here is stored by that already.)
        if (tempId is! String || answers.containsKey(value.id)) {
          answers[value.id] = value;
        }
        final itemId = d.op.op.entityId;
        if (d.op.op.type == 'addItemAmount' &&
            tempId is! String &&
            itemId != null &&
            itemId != value.id) {
          // The line it was added to was ticked or deleted by a housemate
          // meanwhile, so the server made a new one: read them both.
          _owedRefresh.add(value.listId);
          if (await _itemRow(itemId) == null) {
            // Deleted here since, the amount with it.
            await _queueDeleteItem(value.listId, value.id);
            _drainRequested = true;
            continue;
          }
          // Until then the old one is not there beside it, and what was done
          // to it since is meant for the new one. Sent for the old one, an
          // undone delete would put that back as well.
          await _db.replaceTempItemId(
              tempId: itemId,
              server: value,
              keepLocal: await _hasQueuedOpFor(itemId));
          await _db.rewriteOutboxPayloadIds(oldId: itemId, newId: value.id);
          await _db.rewriteOutboxEntityIds(oldId: itemId, newId: value.id);
          adopted.add((from: itemId, to: value.id));
        }
      }
      for (final item in answers.values) {
        // The server's answer must not paint over a row deleted, or changed
        // again, while it was on the way.
        final row = await _itemRow(item.id);
        // A housemate's later change may have been told live meanwhile.
        if (row == null || _isOlder(item, row)) continue;
        await _noteVersion(item);
        if (await _hasQueuedOpFor(item.id)) continue;
        if ((_itemsLanded[item.listId] ?? 0) > asked) {
          // A refresh asked for since has come in, and may hold a newer
          // copy: that one stands until the next.
          _owedRefresh.add(item.listId);
          await (_db.update(_db.listItemsTable)
                ..where((t) => t.id.equals(item.id)))
              .write(ListItemsTableCompanion(updatedAt: Value(item.updatedAt)));
          continue;
        }
        // Its place is the server's as of the last refresh, or the one a
        // drag gave it: an answer to another change says nothing new of it.
        final stored = _withPosition(item, row.position);
        await _db.upsertListItemsRows([
          // A link the phone found itself (after a rename the server drops
          // the old one and sends none) stays while the words are the same;
          // an answer carrying a housemate's rename takes it away.
          _toListItemsRow(item.canonicalItemId == null &&
                  _sameItemWords(row.name, item.name)
              ? _withCanonicalItemId(stored, row.canonicalItemId)
              : stored),
        ]);
      }
      // A clear is not echoed back to this device (it skips its own
      // events), and the server may have removed items a housemate checked
      // that this device never saw checked: drop what it says it removed.
      // A refused delete shows the item again (see [_shownItemOps]); a Retry
      // that lands it takes the item away. Not an item an undo has put back
      // since (its restore is queued).
      final removed = <String>{
        for (final d in done)
          if (d.op.op.type == 'deleteItem')
            d.op.payload['itemId'] as String
          else if (d.op.op.type == 'clearItems' && d.value is Map)
            ...(((d.value as Map)['deleted_ids'] as List?) ?? const [])
                .whereType<String>(),
      };
      if (removed.isNotEmpty) {
        _clearedHere.addAll(removed);
        final restored = {
          for (final op in await _db.getOutboxOpsByType('restoreItem'))
            op.entityId,
        };
        await _db.deleteListItemsByIds(removed.difference(restored).toList());
      }
      for (final listId in listIds) {
        await _patchListPreviewFromLocalItems(listId);
      }
    });
    for (final change in adopted) {
      _announceItemId(change.from, change.to);
    }
    for (final listId in listIds) {
      await _refreshIfOwed(listId);
    }
  }

  /// The most purchase events one upload may carry (the server's cap).
  static const _maxPurchaseEvents = 200;

  /// The most bought-together links one upload may carry: 250 on every
  /// server, more where `/oauth/providers` says `purchase_peer_links`
  /// (set by [listRepositoryProvider]). A trip's ticks name each other, so
  /// this cap, not the event cap, decides how many uploads a week offline
  /// takes.
  int purchasePeerLinks = kDefaultPurchasePeerLinks;
  static const kDefaultPurchasePeerLinks = 250;

  /// Asks what the server takes, once a drain runs (not when the repository
  /// is made, so starting the app signed out asks nothing). The answer
  /// applies from the next upload; until then, 250.
  Future<int> Function()? purchasePeerLinksLookup;

  void _askPurchasePeerLinks() {
    final lookup = purchasePeerLinksLookup;
    if (lookup == null) return;
    purchasePeerLinksLookup = null;
    unawaited(lookup().then((links) => purchasePeerLinks = links,
        onError: (Object _) => purchasePeerLinksLookup = lookup));
  }

  static int _peerLinks(List<Map<String, dynamic>> events) => events.fold(
      0, (sum, event) => sum + ((event['peers'] as List?)?.length ?? 0));

  /// What a queued `recordPurchase` adds to the upload a drain pass is
  /// gathering (see [OutboxBatch.take]): a week of offline ticks goes out in
  /// a few requests instead of one per tick. Null when it belongs to another
  /// household or would pass the server's caps (it starts the next upload),
  /// or when its payload is unreadable (its handler drops it).
  _QueuedPurchases? _takePurchases(OutboxOp op, Map<String, dynamic> payload,
      List<_QueuedPurchases> gathered) {
    final groupId = payload['groupId'];
    final rawEvents = payload['events'];
    if (groupId is! String || rawEvents is! List) return null;
    final events = [
      for (final event in rawEvents.whereType<Map>())
        event.cast<String, dynamic>(),
    ];
    if (gathered.isNotEmpty) {
      if (gathered.first.groupId != groupId) return null;
      final all = [for (final queued in gathered) ...queued.events, ...events];
      if (all.length > _maxPurchaseEvents ||
          _peerLinks(all) > purchasePeerLinks) {
        return null;
      }
    }
    return (op: op, groupId: groupId, events: events);
  }

  /// Sends the gathered purchase ops as one upload. The server keeps each
  /// event once by its id, so a retry that regroups them double-counts
  /// nothing; the key names the exact set, so a retry of this same upload is
  /// answered from the server's record. A refusal of the whole upload is
  /// retried one op at a time, so one bad event fails alone.
  Future<List<Object?>> _sendPurchases(List<_QueuedPurchases> queued) async {
    if (queued.length == 1) {
      final only = queued.single;
      await _syncRecordPurchase(
          only.op.id,
          {'groupId': only.groupId, 'events': only.events},
          only.op.idempotencyKey);
      return const [null];
    }
    final events = [for (final q in queued) ...q.events];
    try {
      await _remote.recordGroceryPurchases(queued.first.groupId, events,
          idempotencyKey: 'recordPurchases:${events.first['id']}:'
              '${events.last['id']}:${events.length}');
    } catch (error) {
      if (classifyOutboxError(error) != OutboxErrorDisposition.permanent) {
        rethrow;
      }
      final errors = <Object?>[];
      for (final q in queued) {
        try {
          await _syncRecordPurchase(q.op.id,
              {'groupId': q.groupId, 'events': q.events}, q.op.idempotencyKey);
          errors.add(null);
        } catch (alone) {
          errors.add(alone);
          // Stop at one to retry, so nothing behind it overtakes it.
          if (classifyOutboxError(alone) != OutboxErrorDisposition.permanent) {
            break;
          }
        }
      }
      return errors;
    }
    for (final q in queued) {
      await _db.deleteOutboxOp(q.op.id);
    }
    return List<Object?>.filled(queued.length, null);
  }

  Future<void> _syncRecordPurchase(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final groupId = payload['groupId'] as String?;
    final rawEvents = payload['events'];
    if (groupId == null || rawEvents is! List) {
      await _db.deleteOutboxOp(opId);
      return;
    }
    final events = rawEvents
        .whereType<Map>()
        .map((event) => event.cast<String, dynamic>())
        .toList(growable: false);
    await _remote.recordGroceryPurchases(groupId, events,
        idempotencyKey: idempotencyKey);
    await _db.deleteOutboxOp(opId);
  }

  // ---------------------------------------------------------------------------
  // Conflict resolution (edit conflicts: 409-with-server-state)
  // ---------------------------------------------------------------------------

  /// "Use theirs": overwrite the local row with the server's current state and
  /// mark the conflict resolved.
  Future<void> resolveConflictAcceptServer(Conflict conflict) async {
    try {
      final server = (jsonDecode(conflict.serverPayloadJson) as Map)
          .cast<String, dynamic>();
      final item = ListItem.fromJson(server);
      await _db.transaction(() async {
        // Deleted here since, or changed again: that is the person's last
        // word on it.
        if (await _itemRow(item.id) == null || await _hasQueuedOpFor(item.id)) {
          return;
        }
        await _db.upsertListItemsRows([_toListItemsRow(item)]);
        await _patchListPreviewFromLocalItems(item.listId);
      });
    } catch (_) {
      // If the server payload can't be parsed, still clear the conflict.
    }
    await _db.resolveConflict(conflict.id);
  }

  /// "Keep mine": re-apply the local edit on top of the server's version by
  /// re-enqueueing the op with the server's current updated_at as the base, so
  /// it no longer conflicts. Falls back gracefully for unknown op types.
  Future<void> resolveConflictKeepLocal(Conflict conflict) async {
    try {
      if (conflict.entityType == 'updateItem') {
        final local = (jsonDecode(conflict.localPayloadJson) as Map)
            .cast<String, dynamic>();
        final server = (jsonDecode(conflict.serverPayloadJson) as Map)
            .cast<String, dynamic>();
        local['expectedUpdatedAt'] = server['updated_at'];
        final patch = local['patch'];
        if (patch is Map) {
          local['base'] = {
            for (final field in patch.keys) field: server[field]
          };
        }
        await _db.enqueueOutbox(
          id: _uuid.v4(),
          type: 'updateItem',
          payload: local,
          // A key of its own: the server answered the conflicting edit's key
          // with the 409 and replays that answer to it.
          idempotencyKey: 'keepMine:${conflict.id}',
          entityType: 'listItem',
          entityId: local['itemId'] as String?,
        );
      }
    } catch (_) {
      // Best-effort; the conflict is cleared regardless so it doesn't linger.
    }
    await _db.resolveConflict(conflict.id);
    _afterLocalWrite();
  }

  // ---------------------------------------------------------------------------
  // SSE real-time sync
  // ---------------------------------------------------------------------------

  /// Start receiving real-time updates for [groupId] via SSE.
  ///
  /// Events that mutate list items are applied directly to local SQLite,
  /// which causes the existing [watchItemsByList] Drift streams to fire.
  void attachSse(SseService sseService, String groupId) {
    if (_sseService == sseService && _sseGroupId == groupId) return;
    _sseService = sseService;
    sseService.connect(groupId);
    _listenSse(sseService.events, groupId);
  }

  /// Subscribes to [events] for [groupId] without touching a network-backed
  /// [SseService], so tests can drive the handler from a plain stream.
  @visibleForTesting
  void listenSseForTest(Stream<SseEvent> events, String groupId) =>
      _listenSse(events, groupId);

  void _listenSse(Stream<SseEvent> events, String groupId) {
    _sseSub?.cancel();
    _sseRefreshes.cancel();
    _sseListRefreshes.cancel();
    _sseGroupId = groupId;
    _sseSub = events.listen(_handleSseEvent);
  }

  /// Releases the repository's own resources (the [listIdChanges] stream).
  void dispose() {
    unawaited(_listIdChanges.close());
    unawaited(_listsDeletedElsewhere.close());
    unawaited(_itemIdChanges.close());
    _sseRefreshes.cancel();
    _sseListRefreshes.cancel();
    _newsWrites.cancel();
  }

  /// Stop the active SSE subscription without closing the service itself.
  void detachSse() {
    _sseSub?.cancel();
    _sseSub = null;
    _sseService = null;
    _sseGroupId = null;
    _sseRefreshes.cancel();
    _sseListRefreshes.cancel();
    _newsWrites.cancel();
    // Asked for with the next refresh instead.
    final unwritten = _news.keys.toList();
    _news.clear();
    _itemsFetched.removeAll(unwritten);
  }

  /// An event brings what it is about as the server has it ([_hear]), or, from
  /// an older server, only names the list and item: then the list is read.
  Future<void> _handleSseEvent(SseEvent event) async {
    if (_sseGroupId == null || event.groupId != _sseGroupId) return;
    if (event.isResync) return _resync(event.groupId);
    if (!event.type.startsWith('list:')) return;
    final inOrder = _inOrder(event);
    if (_unread.contains(event.groupId)) _readListsSoon(event.groupId);
    // The echo of a write this run made, which it already shows. With
    // contents it may tell of a housemate's change to the same line, too.
    if (event.contents == null &&
        event.payload['client_id'] == listSyncClientId) {
      return;
    }
    final tells = event.contents != null && event.type != 'list:deleted';
    if (tells && inOrder && _hear(event)) return;
    final itemId =
        event.payload['item_id'] as String? ?? event.payload['id'] as String?;
    final listId = event.payload['list_id'] as String? ??
        (itemId != null ? await _listIdForItem(itemId) : null);
    if (listId == null) return;
    // Who ticked it, so the tick arrives in their ink (plan 072). Noted
    // before the refetch it schedules shows the tick.
    if (event.type == 'list:item_updated' && itemId != null) {
      final by = event.payload['checked_by'];
      if (by is String && by.isNotEmpty) InkMakers.instance.note(itemId, by);
    }
    if (tells) {
      // From before or after what is here: nobody can tell.
      const ofLists = {'list:created', 'list:updated', 'list:archived'};
      if (ofLists.contains(event.type)) {
        _readListsSoon(event.groupId);
      } else {
        _readItemsSoon(listId);
      }
      return;
    }
    switch (event.type) {
      // A list made, renamed or (un)archived elsewhere; the server sends
      // list:archived both ways, so the refetch decides which.
      case 'list:created':
      case 'list:updated':
      case 'list:archived':
        _readListsSoon(event.groupId);
      case 'list:deleted':
        // Unambiguous, so it goes at once, even when the refetch fails.
        _deletedElsewhere[listId] = _asked;
        await (_db.delete(_db.listsTable)..where((t) => t.id.equals(listId)))
            .go();
        if (!_listsDeletedElsewhere.isClosed) {
          _listsDeletedElsewhere.add(listId);
        }
        if (event.contents == null) _readListsSoon(event.groupId);
      case 'list:item_created':
      case 'list:item_updated':
      case 'list:item_claimed':
      case 'list:item_unclaimed':
      case 'list:items_cleared':
      case 'list:items_reordered':
        _readItemsSoon(listId);
      case 'list:item_deleted':
        // The delete itself is unambiguous, so apply it right away; the
        // refresh reconciles positions and anything else that moved. Unless
        // a change of this device's to the row is queued: the event may be
        // the late echo of a delete undone since, so the read decides.
        if (itemId != null) {
          await _db.transaction(() async {
            if (await _hasQueuedOpFor(itemId)) return;
            _deletedElsewhere[itemId] = _asked;
            await _db.deleteListItemsByIds([itemId]);
            await _patchListPreviewFromLocalItems(listId);
          });
        }
        _readItemsSoon(listId);
    }
  }

  /// Households whose lists must still be read since the live stream missed
  /// changes: the answer got lost. Asked again with the next event or drain.
  final Set<String> _unread = {};

  /// The live stream missed changes it cannot replay: refetch the household's
  /// lists (names, counts, previews, lists deleted elsewhere) and the items
  /// of every list of it this run has fetched.
  Future<void> _resync(String groupId) async {
    _lastHeard.remove(groupId);
    if (syncsLists) _unread.add(groupId);
    final all = _refreshListsAnew(groupId)
        .then<void>((_) {})
        .catchError((Object e, StackTrace st) => reportSilentFailure(e, st));
    if (syncsLists) {
      await all;
      // One question brought them all.
      if (syncsLists) return;
      _unread.remove(groupId);
    }
    for (final listId in [..._itemsFetched]) {
      if (await _db.getListGroupId(listId) == groupId) {
        _readItemsSoon(listId);
      }
    }
  }

  /// Runs every coalesced SSE refresh now (including any queued behind an
  /// in-flight one) and returns once they have all completed.
  @visibleForTesting
  Future<void> flushPendingSseRefreshes() => Future.wait([
        _newsWrites.flush(),
        _sseRefreshes.flush(),
        _sseListRefreshes.flush(),
      ]);

  // ---------------------------------------------------------------------------
  // Mapping
  // ---------------------------------------------------------------------------

  ListsTableCompanion _toListsRow(ItemList list) {
    return ListsTableCompanion(
      id: Value(list.id),
      groupId: Value(list.groupId),
      name: Value(list.name),
      type: Value(list.type),
      // The server sends no count: what this device counted stays, so an
      // empty list is known from one it has not read.
      itemCount: Value.absentIfNull(list.itemCount),
      itemPreviewJson: Value(jsonEncode(list.itemPreview)),
      createdAt: Value(list.createdAt),
      updatedAt: Value(list.updatedAt),
    );
  }

  ItemList _toItemList(ListsTableData row) {
    final preview = _safeStringList(row.itemPreviewJson);
    return ItemList(
      id: row.id,
      groupId: row.groupId,
      name: row.name,
      type: row.type,
      itemCount: row.itemCount,
      itemPreview: preview,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  ListItemsTableCompanion _toListItemsRow(ListItem item) {
    return ListItemsTableCompanion(
      id: Value(item.id),
      listId: Value(item.listId),
      name: Value(item.name),
      quantity: Value(item.quantity),
      unit: Value(item.unit),
      checked: Value(item.checked),
      position: Value(item.position),
      priceCents: Value(item.priceCents),
      canonicalItemId: Value(item.canonicalItemId),
      addedBy: Value(item.addedBy),
      note: Value(item.note),
      createdAt: Value(item.createdAt),
      updatedAt: Value(item.updatedAt),
      // What a line is for is only ever set (plans/072 threads): a copy
      // without the link (an older server's answer, one sent before its meal
      // or chore synced) leaves the stored link as it is.
      forMealPlanId: item.forMealPlanId == null
          ? const Value.absent()
          : Value(item.forMealPlanId),
      forChoreId: item.forChoreId == null
          ? const Value.absent()
          : Value(item.forChoreId),
      // The receipt that ticked it (plans/072 thread 3) lives only while
      // the line is ticked. A ticked copy without it (an older server's, or
      // one sent before its expense synced) leaves the stored one.
      tickedByExpenseId: !item.checked
          ? const Value(null)
          : item.tickedByExpenseId == null
              ? const Value.absent()
              : Value(item.tickedByExpenseId),
      // The server alone says which expense covers a line: a copy without one
      // is a line no expense covers (it was deleted, or the server is older).
      generatedExpenseId: Value(item.generatedExpenseId),
      // Only the server's copies have them. A change made here takes the tag
      // away in the database itself.
      serverVersion: Value.absentIfNull(item.version),
      serverTag: Value.absentIfNull(item.tag),
    );
  }

  ListItem _toListItem(ListItemsTableData row) {
    return ListItem(
      id: row.id,
      listId: row.listId,
      name: row.name,
      quantity: row.quantity,
      unit: row.unit,
      note: row.note,
      checked: row.checked,
      position: row.position,
      priceCents: row.priceCents,
      canonicalItemId: row.canonicalItemId,
      addedBy: row.addedBy,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
      forMealPlanId: row.forMealPlanId,
      forChoreId: row.forChoreId,
      tickedByExpenseId: row.tickedByExpenseId,
      generatedExpenseId: row.generatedExpenseId,
    );
  }

  ListItem _withPosition(ListItem item, int position) {
    if (item.position == position) return item;
    return ListItem(
      id: item.id,
      listId: item.listId,
      name: item.name,
      quantity: item.quantity,
      unit: item.unit,
      note: item.note,
      priceCents: item.priceCents,
      canonicalItemId: item.canonicalItemId,
      checked: item.checked,
      position: position,
      claimedBy: item.claimedBy,
      addedBy: item.addedBy,
      forMealPlanId: item.forMealPlanId,
      forChoreId: item.forChoreId,
      tickedByExpenseId: item.tickedByExpenseId,
      generatedExpenseId: item.generatedExpenseId,
      createdAt: item.createdAt,
      updatedAt: item.updatedAt,
      version: item.version,
    );
  }

  static Map<String, dynamic>? _decodePayload(String payloadJson) {
    try {
      final decoded = jsonDecode(payloadJson);
      if (decoded is Map) return decoded.cast<String, dynamic>();
    } catch (_) {
      // A malformed payload is the drainer's to drop; treat it as empty here.
    }
    return null;
  }

  ListItem _withCanonicalItemId(ListItem item, String? canonicalItemId) {
    return ListItem(
      id: item.id,
      listId: item.listId,
      name: item.name,
      quantity: item.quantity,
      unit: item.unit,
      note: item.note,
      priceCents: item.priceCents,
      canonicalItemId: canonicalItemId,
      checked: item.checked,
      position: item.position,
      claimedBy: item.claimedBy,
      addedBy: item.addedBy,
      forMealPlanId: item.forMealPlanId,
      forChoreId: item.forChoreId,
      tickedByExpenseId: item.tickedByExpenseId,
      generatedExpenseId: item.generatedExpenseId,
      createdAt: item.createdAt,
      updatedAt: item.updatedAt,
      version: item.version,
      tag: item.tag,
    );
  }

  // ---------------------------------------------------------------------------
  // Purchases read from a till receipt
  // ---------------------------------------------------------------------------

  /// Records the household's items found on a scanned receipt as bought at
  /// [purchasedAt], with the same events, bought-together counts and sync op
  /// as a check-off. An item already recorded within
  /// [kPurchaseRecheckWindow] of it (checked off on a list during the trip,
  /// or the same receipt scanned twice) is not counted again. Returns how
  /// many purchases were recorded.
  Future<int> recordReceiptPurchases({
    required String groupId,
    required List<ReceiptPurchase> purchases,
    required DateTime purchasedAt,
  }) async {
    if (purchases.isEmpty) return 0;
    final earliest = purchasedAt.subtract(kPurchaseRecheckWindow);
    final latest = purchasedAt.add(kPurchaseRecheckWindow);
    final nearby = (await _db.getGroupPurchasesSince(
      groupId: groupId,
      since: earliest,
    ))
        .where((p) => !p.purchasedAt.isAfter(latest))
        .toList();
    final alreadyBought = {for (final p in nearby) p.canonicalItemId!};
    final fresh = <ReceiptPurchase>[
      for (final purchase in purchases)
        if (alreadyBought.add(purchase.canonicalItemId)) purchase,
    ];
    if (fresh.isEmpty) return 0;

    // Bought together: everything else on the receipt, and what was checked
    // off on the same trip. Each pair is counted once, by the later event.
    final tripPeers = {
      for (final p in nearby)
        if (p.purchasedAt.difference(purchasedAt).abs() <= kSameTripWindow)
          p.canonicalItemId!,
    };
    final byId = {
      for (final item in await _db.getCanonicalItemsByIds(
        {...tripPeers, for (final p in fresh) p.canonicalItemId}.toList(),
      ))
        item.id: item,
    };
    final recordable = [
      for (final purchase in fresh)
        if (byId.containsKey(purchase.canonicalItemId)) purchase,
    ];
    if (recordable.isEmpty) return 0;

    final events = <Map<String, dynamic>>[];
    final rows = <PurchaseHistoryTableCompanion>[];
    final pairs = <(String, String)>[];
    final earlier = <String>[...tripPeers];
    for (final purchase in recordable) {
      final id = purchase.canonicalItemId;
      final peers = [
        for (final peer in earlier)
          if (peer != id) peer,
      ];
      final eventId = _uuid.v4();
      events.add({
        'id': eventId,
        'canonical_item': _purchaseStub(byId[id]!),
        'quantity': purchase.quantity,
        'unit': null,
        'purchased_at': purchasedAt.toUtc().toIso8601String(),
        'peers': [
          for (final peer in peers)
            if (byId[peer] case final item?) _purchaseStub(item),
        ],
      });
      rows.add(PurchaseHistoryTableCompanion.insert(
        id: eventId,
        groupId: groupId,
        canonicalItemId: Value(id),
        quantity: Value(purchase.quantity),
        version: const Value(0),
        purchasedAt: purchasedAt,
      ));
      for (final peer in peers) {
        pairs.add((id, peer));
      }
      earlier.add(id);
    }

    await _db.transaction(() async {
      for (final row in rows) {
        await _db.insertPurchaseHistory(row);
      }
      for (final (a, b) in pairs) {
        await _db.incrementCooccurrence(
            groupId: groupId, itemAId: a, itemBId: b);
      }
      final firstId = events.first['id'] as String;
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'recordPurchase',
        payload: {'groupId': groupId, 'events': events},
        idempotencyKey: 'recordPurchase:$firstId',
        entityType: 'groceryPurchase',
        entityId: firstId,
      );
    });
    // Drained after the transaction has committed (see _doPurchaseSignal).
    _afterLocalWrite();
    return recordable.length;
  }

  static Map<String, dynamic> _purchaseStub(CanonicalItemsTableData item) => {
        'id': apiCanonicalId(item.id),
        'name_de': item.nameDe,
        'name_en': item.nameEn,
        'category': item.category,
        'default_unit': item.defaultUnit,
      };

  // ---------------------------------------------------------------------------
  // Phase 6: purchase signal on item check-off
  // ---------------------------------------------------------------------------

  /// Records a purchase event and its durable sync intent when an item becomes
  /// checked. Errors remain non-critical to the list toggle, but callers await
  /// completion so a process exit cannot race the local transaction.
  Future<void> _recordPurchaseSignal(
    String listId,
    String itemId,
    ListItemsTableData row, {
    Set<String> excludedPeerItemIds = const {},
  }) =>
      _doPurchaseSignal(
        listId,
        itemId,
        row,
        excludedPeerItemIds: excludedPeerItemIds,
      );

  Future<void> _doPurchaseSignal(
    String listId,
    String itemId,
    ListItemsTableData row, {
    Set<String> excludedPeerItemIds = const {},
  }) async {
    // What this signal changes, journalled for an undo of the tick.
    _PurchaseSignalRecord? record;
    try {
      final rawCanonicalId = row.canonicalItemId;

      final groupId = await _db.getListGroupId(listId);
      if (groupId == null) return;

      final purchasedAt = clock.now();
      if (await _db.hasPurchaseForListItemSince(
        listItemId: itemId,
        since: purchasedAt.subtract(kPurchaseRecheckWindow),
      )) {
        // Unchecked by mistake and checked again: the purchase already counts.
        return;
      }
      record = _PurchaseSignalRecord(
        listId: listId,
        itemId: itemId,
        groupId: groupId,
        at: purchasedAt,
        canonicalBefore: rawCanonicalId,
      );

      // Kept final (not a reassigned var) so it promotes to non-null inside the
      // nested transaction closure below.
      final String canonicalId;
      if (rawCanonicalId != null) {
        canonicalId = rawCanonicalId;
      } else {
        // The resolver couldn't map this word to a canonical item. Instead of
        // learning nothing, tally it; once the household has checked it off
        // enough times it's promoted to a household-local canonical so it can
        // finally surface in suggestions and feed the loop below.
        final normalized = normaliseText(row.name);
        final signalBefore = normalized.isEmpty
            ? null
            : await _db.getLocalItemSignal(
                groupId: groupId, normalizedName: normalized);
        final promoted = await _promotionService.recordUnresolvedCheckoff(
          groupId: groupId,
          rawName: row.name,
        );
        if (normalized.isNotEmpty) {
          final signalAfter = await _db.getLocalItemSignal(
              groupId: groupId, normalizedName: normalized);
          if (signalAfter != null && signalAfter != signalBefore) {
            record.signal = (
              normalized: normalized,
              before: signalBefore,
              after: signalAfter,
            );
          }
        }
        if (promoted == null) return; // still below the promotion threshold
        canonicalId = promoted.canonicalItemId;
        // Bind the list item to the minted canonical so future check-offs take
        // the normal path and the purchase-history/co-occurrence rows below
        // record against it.
        await setCanonicalItemIdLocal(listId, itemId, canonicalId);
        record.linkedCanonicalId = canonicalId;
        if (promoted.justPromoted) {
          record.mintedCanonicalId = canonicalId;
          record.lesson = promoted.lesson;
        }
      }
      // "Bought together" means bought on the same trip, not "ticked on this
      // list at some point": a reused list keeps rows checked weeks ago.
      final tripPurchases = await _db.getGroupPurchasesSince(
        groupId: groupId,
        since: purchasedAt.subtract(kSameTripWindow),
      );
      final peerCanonicalIds = tripPurchases
          .where((p) =>
              p.listItemId != itemId &&
              !excludedPeerItemIds.contains(p.listItemId) &&
              p.canonicalItemId != null &&
              p.canonicalItemId != canonicalId)
          .map((p) => p.canonicalItemId!)
          .toSet()
          .toList();
      final canonicalItems = await _db.getCanonicalItemsByIds(
        {canonicalId, ...peerCanonicalIds}.toList(),
      );
      final byId = {for (final item in canonicalItems) item.id: item};
      final canonical = byId[canonicalId];
      if (canonical == null) return;
      const stub = _purchaseStub;
      final eventId = _uuid.v4();
      final event = <String, dynamic>{
        'id': eventId,
        'canonical_item': stub(canonical),
        'quantity': row.quantity,
        'unit': row.unit,
        'purchased_at': purchasedAt.toUtc().toIso8601String(),
        'peers': [
          for (final peerId in peerCanonicalIds)
            if (byId[peerId] case final peer?) stub(peer),
        ],
      };

      final journal = record;
      await _db.transaction(() async {
        await _db.insertPurchaseHistory(PurchaseHistoryTableCompanion.insert(
          id: eventId,
          groupId: groupId,
          canonicalItemId: Value(canonicalId),
          listItemId: Value(itemId),
          quantity: Value(row.quantity),
          unit: Value(row.unit),
          version: const Value(0),
          purchasedAt: purchasedAt,
        ));
        for (final peerId in peerCanonicalIds) {
          journal.pairs.add((
            a: canonicalId,
            b: peerId,
            before: await _cooccurrenceRow(groupId, canonicalId, peerId),
          ));
          await _db.incrementCooccurrence(
            groupId: groupId,
            itemAId: canonicalId,
            itemBId: peerId,
          );
        }
        await _db.enqueueOutbox(
          id: _uuid.v4(),
          type: 'recordPurchase',
          payload: {
            'groupId': groupId,
            'events': [event]
          },
          idempotencyKey: 'recordPurchase:$eventId',
          entityType: 'groceryPurchase',
          entityId: eventId,
        );
      });
      journal.eventId = eventId;
      // No drain here. Both callers run this inside the transaction of the
      // check-off that triggered it, and a drain started from inside a Drift
      // transaction zone keeps using that transaction after it commits: the
      // request reaches the server, then every local write ("delete the op",
      // "record the attempt") fails with "transaction was used after being
      // closed". The op stays queued with the server already updated, and the
      // banner reads "Syncing" until the app restarts. The callers drain once
      // their transaction has committed.
    } catch (error, stackTrace) {
      // A failed write rolled its pair counts back with it.
      if (record != null && record.eventId == null) record.pairs.clear();
      ErrorReporter().captureException(error, stackTrace: stackTrace);
    } finally {
      if (record != null && record.changedAnything) {
        _purchaseJournal.add(record);
        if (_purchaseJournal.length > _purchaseJournalCapacity) {
          _purchaseJournal.removeRange(
              0, _purchaseJournal.length - _purchaseJournalCapacity);
        }
      }
    }
  }

  /// The co-occurrence row of the pair (a, b) in [groupId], or null.
  Future<ItemCooccurrenceTableData?> _cooccurrenceRow(
    String groupId,
    String a,
    String b,
  ) {
    final first = a.compareTo(b) <= 0 ? a : b;
    final second = a.compareTo(b) <= 0 ? b : a;
    return (_db.select(_db.itemCooccurrenceTable)
          ..where((t) =>
              t.groupId.equals(groupId) &
              t.itemAId.equals(first) &
              t.itemBId.equals(second)))
        .getSingleOrNull();
  }

  /// Puts back what [record] changed on this device, inside the caller's
  /// transaction: the purchase-history row, each bought-together count, the
  /// unrecognised-word tally, a promotion it minted (when its alias upload
  /// has not gone out yet) and the item's grocery link. A count something
  /// else moved since is decremented rather than reset, so that change
  /// survives.
  Future<void> _reverseSignal(_PurchaseSignalRecord record) async {
    final eventId = record.eventId;
    if (eventId != null) {
      await (_db.delete(_db.purchaseHistoryTable)
            ..where((t) => t.id.equals(eventId)))
          .go();
    }
    for (final pair in record.pairs.reversed) {
      final now = await _cooccurrenceRow(record.groupId, pair.a, pair.b);
      if (now == null) continue;
      final before = pair.before;
      final untouched = before == null
          ? now.version == 0 && now.count == 1
          : now.version == before.version + 1 && now.count == before.count + 1;
      final where = _db.itemCooccurrenceTable;
      if (untouched && before == null) {
        await (_db.delete(where)
              ..where((t) =>
                  t.groupId.equals(now.groupId) &
                  t.itemAId.equals(now.itemAId) &
                  t.itemBId.equals(now.itemBId)))
            .go();
      } else {
        await _db.into(where).insertOnConflictUpdate(untouched
            ? before!
            : now.copyWith(count: now.count > 0 ? now.count - 1 : 0));
      }
    }
    // A promotion this tick minted is taken back while no other device can
    // have heard of it (its lesson has not gone out). Once it has, the minted
    // item stays and only the tally is counted down.
    final minted = record.mintedCanonicalId;
    final lesson = record.lesson;
    final keepPromotion =
        minted != null && lesson != null && !await _learning.isUnsent(lesson);
    if (minted != null && !keepPromotion) {
      if (lesson != null) await _learning.takeBack(lesson);
      await (_db.delete(_db.itemAliasesTable)
            ..where((t) =>
                t.groupId.equals(record.groupId) &
                t.canonicalItemId.equals(minted) &
                t.source.equals('local_promotion')))
          .go();
      await (_db.delete(_db.canonicalItemsTable)
            ..where((t) => t.id.equals(minted)))
          .go();
    }
    final signal = record.signal;
    if (signal != null) {
      final now = await _db.getLocalItemSignal(
          groupId: record.groupId, normalizedName: signal.normalized);
      if (now != null && now == signal.after && !keepPromotion) {
        final before = signal.before;
        if (before == null) {
          await (_db.delete(_db.localItemSignalsTable)
                ..where((t) =>
                    t.groupId.equals(record.groupId) &
                    t.normalizedName.equals(signal.normalized)))
              .go();
        } else {
          await _db.upsertLocalItemSignal(before.toCompanion(false));
        }
      } else if (now != null) {
        await _db.upsertLocalItemSignal(now
            .copyWith(count: now.count > 0 ? now.count - 1 : 0)
            .toCompanion(false));
      }
    }
    final linked = record.linkedCanonicalId;
    if (linked != null && linked != record.canonicalBefore && !keepPromotion) {
      final row = await (_db.select(_db.listItemsTable)
            ..where((t) => t.id.equals(record.itemId)))
          .getSingleOrNull();
      if (row != null && row.canonicalItemId == linked) {
        await (_db.update(_db.listItemsTable)
              ..where((t) => t.id.equals(record.itemId)))
            .write(ListItemsTableCompanion(
                canonicalItemId: Value(record.canonicalBefore)));
        await _db.updatePendingListItemCanonicalId(
          entityId: record.itemId,
          canonicalItemId: record.canonicalBefore,
        );
      }
    }
  }

  List<String> _safeStringList(String json) {
    try {
      final decoded = jsonDecode(json);
      if (decoded is List) return decoded.map((e) => e.toString()).toList();
    } catch (_) {
      // Failed to parse JSON string list; return empty.
    }
    return const [];
  }

  static const int _listCardPreviewLines = 4;

  /// Fills the card preview of the [lists] that came without one, asked for at
  /// [since]: from the rows on the device, else from the first items of each.
  Future<void> _hydrateMissingListPreviews(
      List<ItemList> lists, DatabaseMoment since) async {
    for (final list in lists) {
      if (list.itemPreview.isNotEmpty) continue;
      if (list.itemCount == 0) continue;

      try {
        if ((await _db.getItemsByListOnce(list.id)).isNotEmpty) {
          await _patchListPreviewFromLocalItems(list.id);
          continue;
        }

        final asked = ++_asked;
        final remoteItems = await ResponseCacheInterceptor.liveOnly(
          () => _remote.listItems(
            list.id,
            limit: _listCardPreviewLines,
            offset: 0,
          ),
        );
        if (remoteItems.isEmpty) continue;
        await _db.transaction(() async {
          // Rows that came in meanwhile (a refresh, a line added here) say
          // more than these few; and none of these may be one deleted here.
          if (!_db.isCurrent(since) ||
              (_itemsLanded[list.id] ?? 0) > 0 ||
              (await _db.getItemsByListOnce(list.id)).isNotEmpty) {
            return;
          }
          final pending = await _pendingListWrites(list.id, since);
          if (pending.clearsAll || pending.clearsChecked) return;
          await _db.upsertListItemsRows([
            for (final item in remoteItems)
              if (!pending.itemIds.contains(item.id) &&
                  (_deletedElsewhere[item.id] ?? 0) < asked)
                _toListItemsRow(item),
          ]);
          await _patchListPreviewFromLocalItems(list.id,
              itemCount: list.itemCount);
        });
      } catch (_) {
        // Preview hydration is best-effort. The list itself has already loaded.
      }
    }
  }

  /// Writes the card preview and count of [listId] from its rows, and nothing
  /// else of the list: written back whole, a list renamed or deleted between
  /// the read and the write came back as it was. The preview is what is still
  /// open, as the server's is; the ticked lines only when nothing is.
  Future<void> _patchListPreviewFromLocalItems(String listId,
          {int? itemCount}) =>
      _db.transaction(() async {
        final rows = await _db.getItemsByListOnce(listId);
        rows.sort((a, b) {
          final byPos = a.position.compareTo(b.position);
          return byPos != 0 ? byPos : a.id.compareTo(b.id);
        });
        final open = rows.where((row) => !row.checked);
        final preview = jsonEncode((open.isEmpty ? rows : open)
            .map((row) => row.name.trim())
            .where((name) => name.isNotEmpty)
            .take(_listCardPreviewLines)
            .toList());
        final count = itemCount ?? rows.length;
        // Ticks below the first lines change nothing here, and a write redraws
        // every card.
        await (_db.update(_db.listsTable)
              ..where((t) =>
                  t.id.equals(listId) &
                  (t.itemCount.isNull() |
                      t.itemCount.equals(count).not() |
                      t.itemPreviewJson.isNull() |
                      t.itemPreviewJson.equals(preview).not())))
            .write(ListsTableCompanion(
          itemCount: Value(count),
          itemPreviewJson: Value(preview),
        ));
      });

  Future<String?> _listIdForItem(String itemId) async {
    final row = await (_db.select(_db.listItemsTable)
          ..where((t) => t.id.equals(itemId)))
        .getSingleOrNull();
    return row?.listId;
  }
}

/// What one check-off's purchase signal changed on this device (see
/// [ListRepository.withdrawQueuedPurchases]).
class _PurchaseSignalRecord {
  _PurchaseSignalRecord({
    required this.listId,
    required this.itemId,
    required this.groupId,
    required this.at,
    required this.canonicalBefore,
  });

  final String listId;
  final String itemId;
  final String groupId;
  final DateTime at;

  /// The item's grocery link before the signal (null: unrecognised word).
  final String? canonicalBefore;

  /// The purchase-history row and `recordPurchase` op entity id, once one
  /// was recorded.
  String? eventId;

  /// What a promotion taught the household.
  Lesson? lesson;

  /// The unrecognised-word tally row before and after this check-off.
  ({
    String normalized,
    LocalItemSignalsTableData? before,
    LocalItemSignalsTableData after,
  })? signal;

  /// The canonical id the signal linked the item to (a promoted word).
  String? linkedCanonicalId;

  /// The household-local canonical this check-off minted, if it crossed the
  /// promotion threshold.
  String? mintedCanonicalId;

  /// Every bought-together pair counted, with its row before the count.
  final List<({String a, String b, ItemCooccurrenceTableData? before})> pairs =
      [];

  bool get changedAnything =>
      eventId != null ||
      signal != null ||
      linkedCanonicalId != null ||
      mintedCanonicalId != null;
}

/// See [ListRepository._pendingListChanges].
typedef _PendingListChanges = ({
  Set<String> removed,
  Set<String> edited,
  Set<String> created,
  List<({String name, String type})> unanswered,
});

/// See [ListRepository._pendingListWrites].
typedef _PendingListWrites = ({
  /// Some of them were answered while the refresh was on its way.
  bool answered,

  /// Items with a change of this device.
  Set<String> itemIds,

  /// Those of them whose change is still queued.
  Set<String> waiting,

  /// The fields edited, for the items changed only by edits.
  Map<String, Set<String>> editedFields,

  /// Items made here whose create went out and was not answered, as it was
  /// sent, and the ones an amount went out for ([onto]).
  List<({String id, String name, String unit, bool onto})> unanswered,

  /// Items an undo puts back.
  Set<String> restored,
  bool clearsAll,
  bool clearsChecked,
  bool reorders,
});
