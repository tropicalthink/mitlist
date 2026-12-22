import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:dio/dio.dart' show DioException;
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:uuid/uuid.dart';

import '../models/list_models.dart';
import '../utils/coalesced_refresh.dart';
import '../utils/list_line_match.dart';
import '../utils/uuid_validation.dart';
import '../services/api_error_mapper.dart';
import '../services/auth_service.dart' show refusedUnknownField;
import '../services/list_service.dart';
import '../services/error_reporter.dart';
import '../services/scan/receipt_purchase_matcher.dart' show ReceiptPurchase;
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
import '../utils/silent_failure.dart';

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

/// What a clear removed: the rows exactly as they were, and the queued op
/// that tells the server ([opId], null when nothing was removed), so an undo
/// made before that op syncs can withdraw it instead of restoring each row.
class ClearedListItems {
  const ClearedListItems(this.items, this.opId);
  const ClearedListItems.none()
      : items = const [],
        opId = null;

  final List<ListItem> items;
  final String? opId;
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

  /// SSE item events carry only ids (the body is untrusted and the durable
  /// event log stays small), so each one triggers a refetch of the list's
  /// items. A burst of events for one list is coalesced into a single fetch,
  /// and events arriving while a fetch is in flight queue exactly one more.
  late final _sseRefreshes =
      CoalescedRefresh<String>((listId) => refreshItems(listId));

  /// List events (a housemate's new, renamed, archived or deleted list) carry
  /// only the list id: each refetches the household's lists, coalesced the
  /// same way per household.
  late final _sseListRefreshes =
      CoalescedRefresh<String>((groupId) => refreshLists(groupId));

  /// Lists whose whole item set has been fetched since this repository was
  /// created (opened, or refreshed by a live event). Others may only hold the
  /// preview lines `_hydrateMissingListPreviews` cached.
  final Set<String> _itemsFetched = {};

  /// Prefix of the id a list created on this device carries until its
  /// `createList` op has synced. Never a valid server id, so nothing that
  /// holds one can be mistaken for a list the server knows.
  static const String localListIdPrefix = 'local-';

  /// True for a list created offline that the server does not have yet.
  static bool isLocalListId(String listId) =>
      listId.startsWith(localListIdPrefix);

  /// Server id of every list this repository saw sync, keyed by the temporary
  /// id it was created under. In memory on purpose: only live screens and
  /// in-flight calls can still hold a temp id, and none survive a restart.
  final Map<String, String> _syncedListIds = {};
  final StreamController<ListIdChange> _listIdChanges =
      StreamController<ListIdChange>.broadcast();

  /// Emits when a list created offline reaches the server and its rows move
  /// from the temporary id to the server's.
  Stream<ListIdChange> get listIdChanges => _listIdChanges.stream;

  /// Synchronous, so a listener (the list screen following the line being
  /// edited) hears of the new id before the watch stream can publish the
  /// rows without the old one.
  final StreamController<ListItemIdChange> _itemIdChanges =
      StreamController<ListItemIdChange>.broadcast(sync: true);

  /// Emits when an item created on this device moves from its temporary id
  /// to the server's (see [ListItemIdChange]).
  Stream<ListItemIdChange> get itemIdChanges => _itemIdChanges.stream;

  /// Server id of every item this repository saw adopted, keyed by the id it
  /// carried before. In memory, like [_syncedListIds].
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
      final next = _adoptedItemIds[id];
      if (next == null) break;
      id = next;
    }
    return id;
  }

  /// The ops a delete withdrew from an item the server never heard of (its
  /// create was still queued), keyed by item id, so undoing that delete
  /// queues exactly the same create again. In memory: only an open list's
  /// undo history can still ask for them.
  final Map<String, List<OutboxOp>> _withdrawnItemOps = {};

  /// What each check-off's purchase signal changed on this device, newest
  /// last, so undoing the tick can put every count back
  /// ([withdrawQueuedPurchases]). In memory, bounded: undo history is per
  /// visit.
  final List<_PurchaseSignalRecord> _purchaseJournal = [];
  static const int _purchaseJournalCapacity = 500;

  /// Alias uploads for words a check-off just promoted, sent with the next
  /// drain instead of at once so an undone tick can still take its promotion
  /// back. Keyed by the promoted canonical id.
  final Map<String, Future<void> Function()> _pendingAliasUploads = {};

  /// The drain pass running now, if any.
  Future<void>? _activeDrain;

  /// While above zero, a drain asked for waits (see [_holdDrains]).
  int _drainHolds = 0;

  /// The id [listId] is stored under now: the server id when it was a
  /// temporary id that has since synced, otherwise [listId] itself.
  String resolveListId(String listId) => _syncedListIds[listId] ?? listId;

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

  Stream<List<ListItem>> watchItemsByList(String listId) {
    return _db
        .watchItemsByList(resolveListId(listId))
        .map((rows) => rows.map(_toListItem).toList());
  }

  Future<List<ListItem>> getItemsByListOnce(String listId) async {
    final rows = await _db.getItemsByListOnce(resolveListId(listId));
    return rows.map(_toListItem).toList();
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
    final now = DateTime.now();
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

  Future<int> refreshLists(String groupId,
      {int limit = 200, int offset = 0}) async {
    // Taken before the fetch: a create that syncs while it is in flight leaves
    // the outbox, and the server answer may predate it — its new server id
    // must not be pruned as "deleted elsewhere".
    final pendingCreates = (await _db.getOutboxOpsByType('createList'))
        .map((op) => op.entityId)
        .whereType<String>()
        .toList();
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
    await _db.upsertListsRows(await _mergePendingListChanges(remote));
    if (offset == 0 && remote.length < limit) {
      // Lists created here and not yet on the server (or only just) are no
      // stale rows.
      await _db.deleteListsForGroupExcluding(
        groupId,
        {
          ...remote.map((l) => l.id),
          ...pendingCreates,
          ...pendingCreates.map(resolveListId),
        },
      );
    }
    unawaited(_hydrateMissingListPreviews(remote));
    return remote.length;
  }

  /// Server [lists] as cache rows, minus the ones with a delete or archive
  /// still on its way, and with a rename / type change still on its way kept
  /// as it is locally. A change failed for good (refused) waits in the sync
  /// sheet instead, and the list shows as the server holds it.
  Future<List<ListsTableCompanion>> _mergePendingListChanges(
    List<ItemList> lists,
  ) async {
    final pending = await (_db.select(_db.outboxOps)
          ..where((t) =>
              t.type.isIn(const ['updateList', 'archiveList', 'deleteList'])))
        .get();
    final removed = <String>{};
    final edited = <String>{};
    for (final op in pending) {
      if (outboxOpFailedForGood(op)) continue;
      final listId = _decodePayload(op.payloadJson)?['listId'];
      if (listId is! String) continue;
      (op.type == 'updateList' ? edited : removed).add(listId);
    }
    final rows = <ListsTableCompanion>[];
    for (final list in lists) {
      if (removed.contains(list.id)) continue;
      var row = _toListsRow(list);
      if (edited.contains(list.id)) {
        final local = await (_db.select(_db.listsTable)
              ..where((t) => t.id.equals(list.id)))
            .getSingleOrNull();
        if (local != null) {
          row = row.copyWith(name: Value(local.name), type: Value(local.type));
        }
      }
      rows.add(row);
    }
    return rows;
  }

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
    final before = await _pendingListWrites(listId);
    if (offset == 0) {
      // Pruning compares against the whole list: a full first page is not
      // all of it.
      final remote = await _fetchAllItems(listId, pageSize: limit);
      _noteInkMakers(remote);
      await _reconcileListItems(listId, remote, before: before);
      _itemsFetched.add(listId);
      await _patchListPreviewFromLocalItems(listId);
      return remote.length;
    }
    final remote = await ResponseCacheInterceptor.liveOnly(
        () => _remote.listItems(listId, limit: limit, offset: offset));
    _noteInkMakers(remote);
    await _db.upsertListItemsRows(remote.map(_toListItemsRow));
    await _patchListPreviewFromLocalItems(listId);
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
    for (var pages = 0; pages < 40; pages++) {
      final page = await ResponseCacheInterceptor.liveOnly(
          () => _remote.listItems(listId, limit: pageSize, offset: all.length));
      all.addAll(page);
      if (page.length < pageSize) break;
    }
    return all;
  }

  /// Fetches the items of every active list in [groupId] whose whole item set
  /// has not been fetched this session, so counts summed across lists (Home's
  /// "items left") are not limited to the preview lines a list nobody opened
  /// on this device has cached. Once per list per session; a failure is left
  /// for the next call. A few lists at a time: one by one, Home's count
  /// waited a round trip per list.
  Future<void> fetchUnsyncedItems(String groupId) async {
    final lists = await getListsByGroupOnce(groupId);
    final pending = [
      for (final list in lists)
        if (!list.isArchived &&
            !isLocalListId(list.id) &&
            !_itemsFetched.contains(list.id))
          list.id,
    ];
    var next = 0;
    Future<void> worker() async {
      while (next < pending.length) {
        final listId = pending[next++];
        try {
          await refreshItems(listId);
        } catch (_) {
          // Offline or a transient failure: the cached preview stands.
        }
      }
    }

    await Future.wait([for (var i = 0; i < 3; i++) worker()]);
  }

  Future<void> refreshListDetail(String listId) async {
    listId = resolveListId(listId);
    // Created offline and not synced yet: there is nothing to fetch.
    if (isLocalListId(listId)) return;
    final before = await _pendingListWrites(listId);
    final results = await Future.wait<Object>([
      ResponseCacheInterceptor.liveOnly(() => _remote.getList(listId)),
      _fetchAllItems(listId),
    ]);
    final list = results[0] as ItemList;
    final items = results[1] as List<ListItem>;
    await _db.upsertListsRows(await _mergePendingListChanges([list]));
    await _reconcileListItems(listId, items, before: before);
    await _patchListPreviewFromLocalItems(listId);
  }

  /// What the outbox still holds for [listId]'s items that lays over the
  /// server's copy: the items with a change queued (see [_shownItemOps]), and
  /// the queued whole-list clears and reorders. Taken before a refresh's GET
  /// and again after it (see [_reconcileListItems]).
  Future<_PendingListWrites> _pendingListWrites(String listId) async {
    final itemOps = await (_db.select(_db.outboxOps)
          ..where((t) => t.entityType.equals('listItem')))
        .get();
    final itemIds = {for (final op in _shownItemOps(itemOps)) op.entityId!};
    // A queued clear or reorder of the whole list is not tied to any one item,
    // so the server copy (or, offline, the cached copy of it) still shows the
    // rows the clear removed and the order before the reorder.
    final listOps = await (_db.select(_db.outboxOps)
          ..where((t) =>
              t.entityType.equals('list') &
              t.entityId.equals(listId) &
              t.type.isIn(const ['clearItems', 'reorderItems'])))
        .get();
    var clearsAll = false;
    var clearsChecked = false;
    var reorders = false;
    for (final op in listOps) {
      if (op.type == 'reorderItems') {
        reorders = true;
      } else if (!outboxChangeShows(op)) {
        // Refused, a clear waits in the sync sheet; the items show as the
        // server holds them.
        continue;
      } else if (_decodePayload(op.payloadJson)?['onlyChecked'] == true) {
        clearsChecked = true;
      } else {
        clearsAll = true;
      }
    }
    return (
      itemIds: itemIds,
      clearsAll: clearsAll,
      clearsChecked: clearsChecked,
      reorders: reorders,
    );
  }

  /// Reconciles local items for [listId] with the server's current
  /// [serverItems] without ever wiping the table first: server rows are
  /// upserted immediately (so the watch stream never emits an empty gap), then
  /// only local rows the server no longer has AND that aren't still pending in
  /// the outbox are removed. A row created (or edited) locally moments ago and
  /// not yet synced therefore survives a concurrent refresh untouched instead
  /// of vanishing for the round trip and being restored after the fact.
  ///
  /// [before] is what was pending when the GET behind [serverItems] went out.
  /// A write that synced while it was in flight is no longer queued, but the
  /// answer can predate it: it counts as pending here too (an item created
  /// meanwhile under its server id), or the refresh would drop the new item,
  /// bring back a deleted or cleared one, or put back the old value of an
  /// edit, with nothing left to correct it (the app skips its own echoes).
  Future<void> _reconcileListItems(
    String listId,
    List<ListItem> serverItems, {
    required _PendingListWrites before,
  }) async {
    // Canonical slugs are an on-device enrichment and are intentionally not
    // sent to the list API unless they happen to be API UUIDs. Preserve that
    // enrichment when a server refresh returns the same words without a
    // canonical id. Other words without one were renamed, and a rename drops
    // the old words' link on the server: the local link is the old one.
    final beforeRefresh = await _db.getItemsByListOnce(listId);
    final localById = {for (final row in beforeRefresh) row.id: row};
    final enrichedServerItems = serverItems
        .map((item) => switch (localById[item.id]) {
              final local?
                  when item.canonicalItemId == null &&
                      _sameItemWords(local.name, item.name) =>
                _withCanonicalItemId(item, local.canonicalItemId),
              _ => item,
            })
        .toList(growable: false);
    final now = await _pendingListWrites(listId);
    final pendingIds = {
      ...now.itemIds,
      for (final id in before.itemIds) ...[id, resolveItemId(id)],
    };
    // Hold the rows a queued clear removed, and the order a queued reorder
    // set, back until the op has synced, or a refresh would undo them on
    // screen.
    final clearsAll = before.clearsAll || now.clearsAll;
    final clearsChecked = before.clearsChecked || now.clearsChecked;
    final reorders = before.reorders || now.reorders;
    final localPositions = {
      if (reorders)
        for (final row in beforeRefresh) row.id: row.position,
    };
    // A row with an unsynced local edit (or delete) keeps its optimistic state:
    // the server still holds the pre-edit value, and the op's own sync writes
    // the server's answer back. Overwriting it here would flash the old value
    // (or resurrect a deleted row) every time an SSE event lands mid-sync.
    // An item with only queued edits still takes a housemate's change to
    // the other fields now; the fields this device changed keep its values
    // until its edits sync (a 409 then merges them, [_mergeDisjointEdits]).
    final editedFields = await _queuedEditFields(pendingIds);
    await _db.upsertListItemsRows([
      for (final item in enrichedServerItems)
        if ((editedFields[item.id], localById[item.id])
            case (final fields?, final local?))
          _toListItemsRow(_withLocalFields(
              item, _toListItem(local), {...fields, if (reorders) 'position'})),
    ]);
    await _db.upsertListItemsRows(enrichedServerItems
        .where((item) => !pendingIds.contains(item.id))
        .where((item) => !(clearsAll || (clearsChecked && item.checked)))
        .map((item) => switch (localPositions[item.id]) {
              final position? when position != item.position =>
                _withPosition(item, position),
              _ => item,
            })
        .map(_toListItemsRow));

    final serverIds = serverItems.map((i) => i.id).toSet();
    final localRows = await _db.getItemsByListOnce(listId);

    final staleIds = localRows
        .where((r) => !serverIds.contains(r.id) && !pendingIds.contains(r.id))
        .map((r) => r.id)
        .toList();
    if (staleIds.isNotEmpty) {
      await _db.deleteListItemsByIds(staleIds);
    }

    // Push any surviving pending (not-yet-synced) rows past the server's max
    // position so they never collide with a synced position and stay
    // appended at the bottom until they sync, matching prior behavior.
    final pendingRows = localRows
        .where((r) => !serverIds.contains(r.id) && pendingIds.contains(r.id))
        .toList()
      ..sort((a, b) => a.position.compareTo(b.position));
    if (pendingRows.isNotEmpty) {
      var maxPos = -1;
      for (final i in serverItems) {
        if (i.position > maxPos) maxPos = i.position;
      }
      var pos = maxPos + 1;
      final updates = <ListItemsTableCompanion>[];
      for (final row in pendingRows) {
        if (row.position != pos) {
          updates.add(_toListItemsRow(_withPosition(_toListItem(row), pos)));
        }
        pos++;
      }
      if (updates.isNotEmpty) {
        await _db.upsertListItemsRows(updates);
      }
    }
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
    listId = resolveListId(listId);
    final tempId = _uuid.v4();
    final now = DateTime.now();

    // The local row and its durable sync intent are one atomic state change.
    // Otherwise a process death or enqueue failure between the writes leaves
    // an item that can never reach the server. The rows it appends to are read
    // in the same transaction: read before it, items added side by side (a
    // scan, a recipe) all took the same place and the card counted one.
    late final ListItem local;
    await _db.transaction(() async {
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
        forMealPlanId: req.forMealPlanId,
        forChoreId: req.forChoreId,
      );
      await _db.upsertListItemsRows([_toListItemsRow(local)]);
      await _patchListPreviewFromItems(
        listId,
        [...existingRows.map(_toListItem), local],
        itemCount: existingRows.length + 1,
      );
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
          if (req.forMealPlanId != null) 'forMealPlanId': req.forMealPlanId,
          if (req.forChoreId != null) 'forChoreId': req.forChoreId,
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
    listId = resolveListId(listId);
    final now = DateTime.now();
    // Read in the transaction that writes, as in [createItemOfflineFirst]:
    // the same word added twice side by side tops up one line instead of
    // making two at one position.
    late final ListItem local;
    String? tempId;
    await _db.transaction(() async {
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
    listId = resolveListId(listId);
    final row = (await _db.getItemsByListOnce(listId))
        .firstWhereOrNull((candidate) => candidate.id == itemId);
    if (row == null) {
      throw StateError('list item $itemId not found in local cache');
    }
    final item = _toListItem(row);
    final patched = _withCanonicalItemId(item, canonicalItemId);
    await _db.transaction(() async {
      await _db.upsertListItemsRows([_toListItemsRow(patched)]);
      await _db.updatePendingListItemCanonicalId(
        entityId: itemId,
        canonicalItemId: canonicalItemId,
      );
    });
    return patched;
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
    listId = resolveListId(listId);
    itemId = resolveItemId(itemId);
    // Optimistic local patch
    final existingRow = await (_db.select(_db.listItemsTable)
          ..where((t) => t.id.equals(itemId)))
        .getSingleOrNull();
    if (existingRow == null || existingRow.listId != listId) {
      throw StateError('list item $itemId not found in local cache');
    }
    final existing = _toListItem(existingRow);
    // A home screen widget's tick of this item still queued would replay
    // after this change (widget requests drain last) and undo it; this
    // change sets the checked state either way.
    if (req.checked != null) await withdrawWidgetCheck?.call(itemId);
    final patched = req.applyTo(existing, at: DateTime.now());
    // The list card previews the first names by position; a tick, a note or
    // an amount leaves it as it is.
    final previewChanges =
        patched.name != existing.name || patched.position != existing.position;
    await _db.transaction(() async {
      await _db.upsertListItemsRows([_toListItemsRow(patched)]);
      if (previewChanges) await _patchListPreviewFromLocalItems(listId);

      // Optimistic-concurrency base: the server updated_at this edit was based
      // on. Skip it when an edit is already queued for this item — that chain is
      // all ours, so there's no foreign server base to guard against (and using
      // the locally-bumped value would self-conflict).
      final hasPendingEdit =
          await _db.pendingOpCountForEntity('updateItem', itemId) > 0;
      final expectedUpdatedAt =
          hasPendingEdit ? null : existing.updatedAt.toUtc().toIso8601String();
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
        idempotencyKey:
            'updateItem:$itemId:${patched.updatedAt.toIso8601String()}',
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
    final rows = await _db.getItemsByListOnce(listId);
    final row = rows.firstWhereOrNull((r) => r.id == itemId);
    if (row == null || row.checked) return;
    final item = _toListItem(row);
    await _db.upsertListItemsRows([
      _toListItemsRow(ListItem(
        id: item.id,
        listId: item.listId,
        name: item.name,
        quantity: item.quantity,
        unit: item.unit,
        note: item.note,
        checked: true,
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
        updatedAt: DateTime.now(),
      )),
    ]);
    await _patchListPreviewFromLocalItems(listId);
    // A check-off from the widget is a purchase like one in the app.
    await _recordPurchaseSignal(listId, itemId, row);
  }

  /// Records the purchase for a check-off the widget already delivered to the
  /// server itself. A no-op when the row is not cached, and a repeat within
  /// [kPurchaseRecheckWindow] counts once.
  Future<void> recordExternalPurchase(String listId, String itemId) async {
    final rows = await _db.getItemsByListOnce(listId);
    final row = rows.firstWhereOrNull((r) => r.id == itemId);
    if (row == null) return;
    await _recordPurchaseSignal(listId, itemId, row);
  }

  /// Shows an item added outside the app under [tempId] (the native op id)
  /// until its request syncs and [applyServerItem] swaps in the server row.
  /// No-op when the list is not cached.
  Future<void> applyExternalAdd(
    String listId, {
    required String tempId,
    required String name,
  }) async {
    if (await _db.getListGroupId(listId) == null) return;
    final rows = await _db.getItemsByListOnce(listId);
    if (rows.any((r) => r.id == tempId)) return;
    var maxPos = -1;
    for (final r in rows) {
      if (r.position > maxPos) maxPos = r.position;
    }
    final now = DateTime.now();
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
  }

  /// The server answered "Generate expense" on [listId] with [expenseId]: its
  /// priced lines are covered now, which a shopping trip leaves out.
  Future<void> markListCharged(String listId, String expenseId) =>
      _db.markListItemsCharged(expenseId, listId: resolveListId(listId));

  /// Stores an item as the server returned it. With [tempId], replaces that
  /// optimistic row and points queued ops at the server id.
  Future<void> applyServerItem(ListItem server, {String? tempId}) async {
    if (tempId != null && tempId != server.id) {
      await _db.transaction(() async {
        await _db.replaceTempItemId(tempId: tempId, server: server);
        await _db.rewriteOutboxPayloadIds(oldId: tempId, newId: server.id);
        await _db.rewriteOutboxEntityIds(oldId: tempId, newId: server.id);
      });
      _announceItemId(tempId, server.id);
    } else {
      await _db.upsertListItemsRows([_toListItemsRow(server)]);
    }
    await _patchListPreviewFromLocalItems(server.listId);
  }

  /// Drops the optimistic row of an outside add the server refused.
  Future<void> discardExternalAdd(String listId, String tempId) async {
    await _db.deleteListItemsByIds([tempId]);
    await _patchListPreviewFromLocalItems(listId);
  }

  Future<void> deleteListLocal(String listId) async {
    await (_db.delete(_db.listsTable)..where((t) => t.id.equals(listId))).go();
    await (_db.delete(_db.listItemsTable)
          ..where((t) => t.listId.equals(listId)))
        .go();
  }

  Future<void> reorderItemsOfflineFirst(
    String listId,
    List<String> itemIdsInOrder,
  ) async {
    listId = resolveListId(listId);
    final existingRows = await _db.getItemsByListOnce(listId);
    final byId = {for (final row in existingRows) row.id: _toListItem(row)};

    final patched = <ListItemsTableCompanion>[];
    for (var i = 0; i < itemIdsInOrder.length; i++) {
      final existing = byId[itemIdsInOrder[i]];
      if (existing == null) continue;
      patched.add(
        _toListItemsRow(
          ListItem(
            id: existing.id,
            listId: existing.listId,
            name: existing.name,
            quantity: existing.quantity,
            unit: existing.unit,
            note: existing.note,
            checked: existing.checked,
            position: i,
            priceCents: existing.priceCents,
            canonicalItemId: existing.canonicalItemId,
            claimedBy: existing.claimedBy,
            addedBy: existing.addedBy,
            forMealPlanId: existing.forMealPlanId,
            forChoreId: existing.forChoreId,
            tickedByExpenseId: existing.tickedByExpenseId,
            generatedExpenseId: existing.generatedExpenseId,
            createdAt: existing.createdAt,
            updatedAt: DateTime.now(),
          ),
        ),
      );
    }

    await _db.transaction(() async {
      await _db.upsertListItemsRows(patched);
      await _patchListPreviewFromLocalItems(listId);
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'reorderItems',
        payload: {'listId': listId, 'itemIds': itemIdsInOrder},
        idempotencyKey:
            'reorderItems:$listId:${DateTime.now().toIso8601String()}',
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
    listId = resolveListId(listId);
    itemId = resolveItemId(itemId);
    var queued = false;
    await _holdDrains(() async {
      final canWithdraw = !_isDraining;
      await _db.transaction(() async {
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
  /// redo) needs no request, and housemates never see it come back. Runs
  /// inside the caller's transaction, with no drain running. Returns whether
  /// it did.
  Future<bool> _withdrawUnsentRestore(String itemId) async =>
      await (_db.delete(_db.outboxOps)
            ..where((t) =>
                t.type.equals('restoreItem') &
                t.entityId.equals(itemId) &
                t.sent.equals(false)))
          .go() >
      0;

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
    listId = resolveListId(listId);
    final only = itemIds?.toSet();
    final rows = await _db.getItemsByListOnce(listId);
    final targets = rows
        .where((r) => r.checked != checked)
        .where((r) => only == null || only.contains(r.id))
        .toList();
    if (targets.isEmpty) return const [];
    // As in [updateItemOfflineFirst]: a widget's tick still queued would
    // replay after this change and undo it.
    for (final r in targets) {
      await withdrawWidgetCheck?.call(r.id);
    }

    final now = DateTime.now();
    final patched = <ListItemsTableCompanion>[];
    for (final r in targets) {
      final existing = _toListItem(r);
      patched.add(_toListItemsRow(ListItem(
        id: existing.id,
        listId: existing.listId,
        name: existing.name,
        quantity: existing.quantity,
        unit: existing.unit,
        note: existing.note,
        checked: checked,
        position: existing.position,
        priceCents: existing.priceCents,
        canonicalItemId: existing.canonicalItemId,
        claimedBy: existing.claimedBy,
        addedBy: existing.addedBy,
        forMealPlanId: existing.forMealPlanId,
        forChoreId: existing.forChoreId,
        // A tick or untick by hand is no receipt's.
        tickedByExpenseId:
            checked == existing.checked ? existing.tickedByExpenseId : null,
        generatedExpenseId: existing.generatedExpenseId,
        createdAt: existing.createdAt,
        updatedAt: now,
      )));
    }
    // The rows and their sync intents are one atomic change, as for a single
    // edit: a process death between them must not leave checks the server
    // never hears about. A tick (or untick) still queued and unsent that this
    // change takes straight back is withdrawn instead: the server never hears
    // of either (the undo arrow on a tick, while the list holds the outbox).
    await _holdDrains(() => _db.transaction(() async {
          final canWithdraw = !_isDraining;
          await _db.upsertListItemsRows(patched);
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
              idempotencyKey: 'updateItem:${r.id}:${now.toIso8601String()}',
              entityType: 'listItem',
              entityId: r.id,
            );
          }
        }));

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
  /// stream emit, so the list empties instantly) and queues a single
  /// `clearItems` op for the server, so it works offline and syncs when online.
  /// Returns the rows it removed and that op's id.
  Future<ClearedListItems> clearItemsOfflineFirst(
    String listId, {
    required bool onlyChecked,
  }) async {
    listId = resolveListId(listId);
    final rows = await _db.getItemsByListOnce(listId);
    final targets =
        (onlyChecked ? rows.where((r) => r.checked) : rows).toList();
    if (targets.isEmpty) return const ClearedListItems.none();
    final ids = targets.map((r) => r.id).toList();
    final opId = _uuid.v4();

    await _db.transaction(() async {
      await (_db.delete(_db.listItemsTable)..where((t) => t.id.isIn(ids))).go();
      await _patchListPreviewFromLocalItems(listId);
      await _db.enqueueOutbox(
        id: opId,
        type: 'clearItems',
        payload: {'listId': listId, 'onlyChecked': onlyChecked},
        idempotencyKey:
            'clearItems:$listId:${DateTime.now().toIso8601String()}',
        entityType: 'list',
        entityId: listId,
      );
    });

    _afterLocalWrite();
    return ClearedListItems(
      [for (final row in targets) _toListItem(row)],
      opId,
    );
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

  /// Puts deleted or cleared rows back exactly as they were. A delete (or
  /// the clear [clearOpId]) never sent, with no drain running, is simply
  /// withdrawn: the server never hears of it. Otherwise the server already
  /// removed the row (or is about to), and a `restoreItem` op asks it to put
  /// the same row back; an older server without that route gets the row
  /// re-created instead, and the new id is announced on [itemIdChanges].
  ///
  /// Nothing here records a purchase, even for a checked row.
  Future<void> restoreItemsOfflineFirst(
    String listId,
    List<ListItem> items, {
    String? clearOpId,
  }) async {
    listId = resolveListId(listId);
    if (items.isEmpty) return;
    await _holdDrains(() async {
      final canWithdraw = !_isDraining;
      await _db.transaction(() async {
        var clearWithdrawn = false;
        if (canWithdraw && clearOpId != null) {
          clearWithdrawn = await (_db.delete(_db.outboxOps)
                    ..where(
                        (t) => t.id.equals(clearOpId) & t.sent.equals(false)))
                  .go() >
              0;
        }
        for (final snapshot in items) {
          final item = snapshot.listId == listId
              ? snapshot
              : _withListId(snapshot, listId);
          await _db.upsertListItemsRows([_toListItemsRow(item)]);
          // Never reached the server: queue its own create (and edits) again,
          // exactly as they were, instead of asking the server to restore it.
          final withdrawnOps = _withdrawnItemOps.remove(item.id);
          if (withdrawnOps != null) {
            for (final op in withdrawnOps) {
              await _db
                  .into(_db.outboxOps)
                  .insert(op, mode: InsertMode.insertOrReplace);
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
          if (clearWithdrawn) continue;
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
            },
            idempotencyKey:
                'restoreItem:${item.id}:${DateTime.now().toIso8601String()}',
            entityType: 'listItem',
            entityId: item.id,
          );
        }
        await _patchListPreviewFromLocalItems(listId);
      });
    });
    _afterLocalWrite();
  }

  /// Removes [itemIds] in one local write, queueing a `deleteItem` for each
  /// (redoing a clear removes exactly the rows it removed the first time).
  Future<void> deleteItemsOfflineFirst(
    String listId,
    Iterable<String> itemIds,
  ) async {
    listId = resolveListId(listId);
    final ids = itemIds.toSet().toList();
    if (ids.isEmpty) return;
    var queued = false;
    await _holdDrains(() async {
      final canWithdraw = !_isDraining;
      await _db.transaction(() async {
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

  ListItem _withListId(ListItem item, String listId) => ListItem(
        id: item.id,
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
    listId = resolveListId(listId);
    final patch = req.toJson();
    if (patch.isEmpty) return;
    var queued = false;
    await _db.transaction(() async {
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
        idempotencyKey:
            'updateList:$listId:${DateTime.now().toIso8601String()}',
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
    listId = resolveListId(listId);
    await _db.transaction(() async {
      await (_db.delete(_db.listsTable)..where((t) => t.id.equals(listId)))
          .go();
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'archiveList',
        payload: {'listId': listId},
        idempotencyKey:
            'archiveList:$listId:${DateTime.now().toIso8601String()}',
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
    listId = resolveListId(listId);
    var queue = !isLocalListId(listId);
    await _db.transaction(() async {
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
    listId = resolveListId(listId);
    await _db.transaction(() async {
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
        idempotencyKey:
            'setListReminder:$listId:${DateTime.now().toIso8601String()}',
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
    final before = {
      for (final listId in serverIds) listId: await _pendingListWrites(listId),
    };
    final result = await ResponseCacheInterceptor.liveOnly(
        () => _remote.getShoppingTrip(serverIds, groupId: groupId));
    final rawLists = result['lists'];
    if (rawLists is! List) return;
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
      await _reconcileListItems(listId, items, before: before[listId]!);
      _itemsFetched.add(listId);
      await _patchListPreviewFromLocalItems(listId);
    }
  }

  // ---------------------------------------------------------------------------
  // Products and shopping locations (household catalog)
  // ---------------------------------------------------------------------------

  /// Queues a product for the household catalog and returns it under a
  /// temporary id. The catalog is not a cached table; screens merge
  /// [queuedProducts] into what the server (or its cached response) lists.
  Future<Product> createProductOfflineFirst(CreateProductRequest req) async {
    final tempId = '$localListIdPrefix${_uuid.v4()}';
    final now = DateTime.now();
    await _db.enqueueOutbox(
      id: _uuid.v4(),
      type: 'createProduct',
      payload: {'tempId': tempId, 'name': req.name, 'request': req.toJson()},
      idempotencyKey: 'createProduct:$tempId',
      entityType: 'product',
      entityId: tempId,
    );
    _afterLocalWrite();
    return Product(
      id: tempId,
      groupId: req.groupId,
      name: req.name,
      barcode: req.barcode,
      unit: req.unit,
      storeId: req.storeId,
      minStock: req.minStock,
      inStock: req.inStock,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// Products of [groupId] still waiting in the outbox, oldest first.
  Future<List<Product>> queuedProducts(String groupId) async {
    final products = <Product>[];
    for (final op in await _db.getOutboxOpsByType('createProduct')) {
      final payload = _decodePayload(op.payloadJson);
      final request = payload?['request'];
      if (request is! Map || request['group_id'] != groupId) continue;
      products.add(Product(
        id: payload?['tempId'] as String? ?? op.id,
        groupId: groupId,
        name: request['name'] as String? ?? '',
        barcode: request['barcode'] as String? ?? '',
        unit: request['unit'] as String? ?? '',
        createdAt: op.createdAt,
        updatedAt: op.createdAt,
      ));
    }
    return products;
  }

  /// Queues a shopping location; see [createProductOfflineFirst].
  Future<ShoppingLocation> createShoppingLocationOfflineFirst(
    CreateShoppingLocationRequest req,
  ) async {
    final tempId = '$localListIdPrefix${_uuid.v4()}';
    final now = DateTime.now();
    await _db.enqueueOutbox(
      id: _uuid.v4(),
      type: 'createShoppingLocation',
      payload: {'tempId': tempId, 'name': req.name, 'request': req.toJson()},
      idempotencyKey: 'createShoppingLocation:$tempId',
      entityType: 'shoppingLocation',
      entityId: tempId,
    );
    _afterLocalWrite();
    return ShoppingLocation(
      id: tempId,
      groupId: req.groupId,
      name: req.name,
      sortOrder: req.sortOrder,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// Shopping locations of [groupId] still waiting in the outbox.
  Future<List<ShoppingLocation>> queuedShoppingLocations(
    String groupId,
  ) async {
    final locations = <ShoppingLocation>[];
    for (final op in await _db.getOutboxOpsByType('createShoppingLocation')) {
      final payload = _decodePayload(op.payloadJson);
      final request = payload?['request'];
      if (request is! Map || request['group_id'] != groupId) continue;
      locations.add(ShoppingLocation(
        id: payload?['tempId'] as String? ?? op.id,
        groupId: groupId,
        name: request['name'] as String? ?? '',
        sortOrder: (request['sort_order'] as num?)?.toInt() ?? 0,
        createdAt: op.createdAt,
        updatedAt: op.createdAt,
      ));
    }
    return locations;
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
      _sendPendingAliasUploads();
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
    await _withholdUnsendableLinks();
    _widgetAddsQueued = {
      for (final op in await _db.getOutboxOpsByType(_widgetRequestOp)) op.id,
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
    return more || morePurchases;
  }

  /// The outbox type of a home screen widget's queued request
  /// (`WidgetOpsRepository.outboxType`). A widget's item add is queued under
  /// its op id, which is also the id its optimistic row is shown under.
  static const _widgetRequestOp = 'widgetRequest';

  /// Items this pass must not send changes for, because the server does not
  /// have them: a home screen widget's queued add (its op id is the item's
  /// id) and an add that failed, before or during this pass.
  Set<String> _addsNotOnServer = {};

  /// Ids of the home screen widget requests queued when the pass began.
  Set<String> _widgetAddsQueued = const {};

  /// The temporary id of the item an op of [type] creates, if it creates one.
  static String? _itemAddedBy(String type, Map<String, dynamic>? payload) {
    if (type != 'createItem' && type != 'addItemAmount') return null;
    final tempId = payload?['tempId'];
    return tempId is String ? tempId : null;
  }

  /// Whether [op] changes an item the server does not have yet; sent now it
  /// would meet a 404 and take the item off the list. A reorder never
  /// waits: the server skips ids it does not know.
  bool _waitsForItemAdd(OutboxOp op, Map<String, dynamic> payload) =>
      _addsNotOnServer.contains(payload['itemId']);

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
            await _listIsGone(listId) != true) {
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
      final serverId = _syncedListIds[listId];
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
      // Gone means the user deleted the list while this request was in
      // flight; deleting it took the op and every op behind it along.
      final stillQueued = await _db.getOutboxOpById(opId) != null;
      final local = await (_db.select(_db.listsTable)
            ..where((t) => t.id.equals(tempId)))
          .getSingleOrNull();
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

      if (!stillQueued) {
        await _db.enqueueOutbox(
          id: _uuid.v4(),
          type: 'deleteList',
          payload: {'listId': created.id},
          idempotencyKey: 'deleteList:${created.id}',
          entityType: 'list',
          entityId: created.id,
        );
      } else if (local != null &&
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
          idempotencyKey:
              'updateList:${created.id}:${DateTime.now().toIso8601String()}',
          entityType: 'list',
          entityId: created.id,
        );
      }
    });

    _syncedListIds[tempId] = created.id;
    if (_itemsFetched.remove(tempId)) _itemsFetched.add(created.id);
    if (!_listIdChanges.isClosed) {
      _listIdChanges.add((from: tempId, to: created.id));
    }
    // The pass that ran this fetched its batch before any op enqueued above.
    _drainRequested = true;
    await _patchListPreviewFromLocalItems(created.id);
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
    var type = patch['type'] as String?;
    if (type == null) {
      final row = await (_db.select(_db.listsTable)
            ..where((t) => t.id.equals(listId)))
          .getSingleOrNull();
      if (row != null && row.type.isNotEmpty) type = row.type;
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
    // Back on screen if a refusal had put it there before a Retry.
    await (_db.delete(_db.listsTable)..where((t) => t.id.equals(listId))).go();
    await _db.deleteOutboxOp(opId);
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
    // Back on screen if a refusal had put it there before a Retry.
    await deleteListLocal(listId);
    await _db.deleteOutboxOp(opId);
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
      await _db.transaction(() => _adoptServerItemId(itemId, adopted));
      _announceItemId(itemId, server.id);
      await _db.deleteOutboxOp(opId);
      await _patchListPreviewFromLocalItems(listId);
      return;
    }

    // Same id. Take the server's row (its updated_at is the base the next
    // edit is checked against) unless the row is gone again locally or has
    // its own edit queued behind this op.
    final hasPendingEdit =
        await _db.pendingOpCountForEntity('updateItem', itemId) > 0;
    final stillShown = await (_db.select(_db.listItemsTable)
              ..where((t) => t.id.equals(itemId)))
            .getSingleOrNull() !=
        null;
    if (stillShown && !hasPendingEdit) {
      await _db.upsertListItemsRows(
          [_toListItemsRow(_withCanonicalItemId(server, canonicalId))]);
    }
    await _db.deleteOutboxOp(opId);
    await _patchListPreviewFromLocalItems(listId);
  }

  /// Swaps the optimistic row [tempId] for [server] and points queued ops at
  /// the server id. A row the user removed while its create was queued (a
  /// delete, a clear) is not brought back: the op that removed it is queued
  /// too, now aimed at the server id, and the server copy goes with it.
  Future<void> _adoptServerItemId(String tempId, ListItem server) async {
    final stillShown = await (_db.select(_db.listItemsTable)
              ..where((t) => t.id.equals(tempId)))
            .getSingleOrNull() !=
        null;
    if (stillShown) {
      await _db.replaceTempItemId(tempId: tempId, server: server);
    }
    await _db.rewriteOutboxPayloadIds(oldId: tempId, newId: server.id);
    await _db.rewriteOutboxEntityIds(oldId: tempId, newId: server.id);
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
  /// it had not said that it takes links.
  final Set<String> _linksUntold = {};

  /// The server takes links after all: it is told those of [_linksUntold].
  Future<void> _tellLinks() => _db.transaction(() async {
        for (final id in _linksUntold.map(resolveItemId)) {
          final row = await (_db.select(_db.listItemsTable)
                ..where((t) => t.id.equals(id)))
              .getSingleOrNull();
          if (row == null) continue;
          final patch = {
            if (row.forMealPlanId case final meal? when isApiUuid(meal))
              'for_meal_plan_id': meal,
            if (row.forChoreId case final chore? when isApiUuid(chore))
              'for_chore_id': chore,
          };
          if (patch.isEmpty) continue;
          await _enqueueLink(_db, listId: row.listId, itemId: id, patch: patch);
        }
        _linksUntold.clear();
      });

  /// Before a pass sends anything: a link a queued op cannot send now (its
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
          // A tick's receipt (plans/072 thread 3), the same way. An expense
          // saved on this device has an id shaped like the server's: it is
          // still local while its create is queued.
          final receipt = patch['ticked_by_expense_id'];
          if (receipt is String &&
              !(_receiptInk &&
                  isApiUuid(receipt) &&
                  await _db.pendingOpCountForEntity('createExpense', receipt) ==
                      0)) {
            patch.remove('ticked_by_expense_id');
            changed = true;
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
      if (_itemLinks && _linksUntold.isNotEmpty) await _tellLinks();
    }
    final receipts = receiptInkLookup;
    if (receipts != null && !_receiptInk) {
      try {
        _receiptInk = await receipts() == true;
      } catch (_) {
        // Unknown: the receipt stays on the device.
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
    final outcomes =
        List.of(await _sendListOpRequests([for (final op in ops) op.request]));
    await _settleAddLinks(ops, outcomes);
    await _storeListOpOutcomes(ops, outcomes);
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
      final clash = patch.keys.cast<String>().any((field) =>
          !_sameFieldValue(field, current[field], base[field]) &&
          !_sameFieldValue(field, current[field], patch[field]));
      if (clash) continue;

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
        if (row != null) {
          final theirs = ListItem.fromJson(current);
          await _db.upsertListItemsRows([
            _toListItemsRow(_withLocalFields(theirs, _toListItem(row),
                {...patch.keys.cast<String>(), ...later}))
          ]);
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

  /// The fields each of [itemIds] has queued edits of, for the items whose
  /// queued ops are all edits (a queued create, delete or restore keeps the
  /// row as this device has it).
  Future<Map<String, Set<String>>> _queuedEditFields(
      Set<String> itemIds) async {
    if (itemIds.isEmpty) return const {};
    final ops = await (_db.select(_db.outboxOps)
          ..where((t) => t.entityId.isIn(itemIds)))
        .get();
    final fields = <String, Set<String>>{};
    final other = <String>{};
    for (final op in _shownItemOps(ops)) {
      final id = op.entityId!;
      if (op.type != 'updateItem') {
        other.add(id);
        continue;
      }
      final patch = _decodePayload(op.payloadJson)?['patch'];
      (fields[id] ??= {})
          .addAll(patch is Map ? patch.keys.cast<String>() : const []);
    }
    return {
      for (final e in fields.entries)
        if (!other.contains(e.key)) e.key: e.value
    };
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
  /// fields this device has edited and not yet synced. Keeps [mine]'s
  /// version, so the next edit still chains onto the queued ones.
  static ListItem _withLocalFields(
      ListItem theirs, ListItem mine, Set<String> fields) {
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
      updatedAt: mine.updatedAt,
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
    final asked = <String, bool?>{};
    for (var i = 0; i < errors.length; i++) {
      final error = errors[i];
      if (error == null || !_isNotFound(error)) continue;
      final listId = ops[i].payload['listId'] as String;
      if (!asked.containsKey(listId)) asked[listId] = await _listIsGone(listId);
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
      for (final i in goneItemOps) {
        await _db.deleteOutboxOp(ops[i].op.id);
      }
      await _db.deleteListItemsByIds([
        for (final i in goneItemOps) ops[i].payload['itemId'] as String,
      ]);
    });
    for (var i = 0; i < errors.length; i++) {
      if (gone.contains(ops[i].payload['listId'])) errors[i] = null;
    }
    for (final i in goneItemOps) {
      errors[i] = null;
    }
  }

  /// The ops that change one existing item, named by `itemId`.
  static const Set<String> _itemOpTypes = {'updateItem', 'deleteItem'};

  /// True when the server answers [listId] with a 404, false when it has it,
  /// null when it could not say.
  Future<bool?> _listIsGone(String listId) async {
    try {
      await _remote.getList(listId);
      return false;
    } catch (e) {
      return _isNotFound(e) ? true : null;
    }
  }

  /// Keeps what the server accepted of [ops], in one transaction, so a
  /// screen redraws once per request rather than once per op: items created
  /// move to their server ids, edited items take the server's row, the ops
  /// leave the outbox, and each list's card preview is patched once. Then
  /// announces the new item ids.
  Future<void> _storeListOpOutcomes(
      List<_QueuedListOp> ops, List<ListOpOutcome> outcomes) async {
    final done = [
      for (var i = 0; i < outcomes.length; i++)
        if (outcomes[i].error == null) (op: ops[i], value: outcomes[i].value),
    ];
    if (done.isEmpty) return;
    final doneIds = [for (final d in done) d.op.op.id];
    final adopted = <ListItemIdChange>[];
    await _db.transaction(() async {
      for (final d in done) {
        final tempId = d.op.payload['tempId'];
        final created = d.value;
        if (tempId is String && created is ListItem) {
          await _adoptServerItemId(tempId, created);
          adopted.add((from: tempId, to: created.id));
        }
      }
      await (_db.delete(_db.outboxOps)..where((t) => t.id.isIn(doneIds))).go();

      final edited = <String, ListItem>{
        for (final d in done)
          if (d.op.op.type == 'updateItem' && d.value is ListItem)
            (d.value as ListItem).id: d.value as ListItem,
      };
      if (edited.isNotEmpty) {
        // The server's copy of an edit must not paint over a row deleted, or
        // edited again, while it was on the way.
        final rows = await (_db.select(_db.listItemsTable)
              ..where((t) => t.id.isIn(edited.keys)))
            .get();
        final shown = rows.map((row) => row.id).toSet();
        // A link the phone found itself (after a rename the server drops
        // the old one and sends none) stays while the words are the same;
        // an answer carrying a housemate's rename takes it away.
        final localCanonical = {
          for (final row in rows)
            if (row.canonicalItemId != null &&
                _sameItemWords(row.name, edited[row.id]!.name))
              row.id: row.canonicalItemId!,
        };
        final editedAgain = (await (_db.select(_db.outboxOps)
                  ..where((t) =>
                      t.type.equals('updateItem') &
                      t.entityId.isIn(edited.keys)))
                .get())
            .map((op) => op.entityId)
            .toSet();
        await _db.upsertListItemsRows([
          for (final item in edited.values)
            if (shown.contains(item.id) && !editedAgain.contains(item.id))
              _toListItemsRow(item.canonicalItemId != null
                  ? item
                  : _withCanonicalItemId(item, localCanonical[item.id])),
        ]);
      }
      // A clear is not echoed back to this device (it skips its own
      // events), and the server may have removed items a housemate checked
      // that this device never saw checked: drop what it says it removed.
      final cleared = <String>[
        for (final d in done)
          if (d.op.op.type == 'clearItems' && d.value is Map)
            ...(((d.value as Map)['deleted_ids'] as List?) ?? const [])
                .whereType<String>(),
      ];
      if (cleared.isNotEmpty) await _db.deleteListItemsByIds(cleared);
      // A refused delete shows the item again (see [_shownItemOps]); a Retry
      // that lands it takes the item away, unless an undo has put it back
      // since (its restore is queued).
      final deleted = {
        for (final d in done)
          if (d.op.op.type == 'deleteItem') d.op.payload['itemId'] as String,
      };
      if (deleted.isNotEmpty) {
        final restored = await (_db.select(_db.outboxOps)
              ..where((t) =>
                  t.type.equals('restoreItem') & t.entityId.isIn(deleted)))
            .get();
        await _db.deleteListItemsByIds(deleted
            .difference({for (final op in restored) op.entityId}).toList());
      }
      for (final listId in {for (final d in done) d.op.payload['listId']}) {
        await _patchListPreviewFromLocalItems(listId as String);
      }
    });
    for (final change in adopted) {
      _announceItemId(change.from, change.to);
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
      await _db.upsertListItemsRows([_toListItemsRow(item)]);
      await _patchListPreviewFromLocalItems(item.listId);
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
    unawaited(_itemIdChanges.close());
  }

  /// Stop the active SSE subscription without closing the service itself.
  void detachSse() {
    _sseSub?.cancel();
    _sseSub = null;
    _sseService = null;
    _sseGroupId = null;
    _sseRefreshes.cancel();
    _sseListRefreshes.cancel();
  }

  /// Events name the list and item by id only (the server publishes thin
  /// domain events; see `publishDomainEvent` in the backend), so the handler
  /// never trusts the body for content and refetches the list instead.
  Future<void> _handleSseEvent(SseEvent event) async {
    if (_sseGroupId == null || event.groupId != _sseGroupId) return;
    if (event.isResync) return _resync(event.groupId);
    if (!event.type.startsWith('list:')) return;
    // The echo of a write this run made, which it already shows.
    if (event.payload['client_id'] == listSyncClientId) return;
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
    switch (event.type) {
      // A list made, renamed or (un)archived elsewhere; the server sends
      // list:archived both ways, so the refetch decides which.
      case 'list:created':
      case 'list:updated':
      case 'list:archived':
        _sseListRefreshes.schedule(event.groupId);
      case 'list:deleted':
        // Unambiguous, so it goes at once, even when the refetch fails.
        await (_db.delete(_db.listsTable)..where((t) => t.id.equals(listId)))
            .go();
        _sseListRefreshes.schedule(event.groupId);
      case 'list:item_created':
      case 'list:item_updated':
      case 'list:item_claimed':
      case 'list:item_unclaimed':
      case 'list:items_cleared':
      case 'list:items_reordered':
        _sseRefreshes.schedule(listId);
      case 'list:item_deleted':
        // The delete itself is unambiguous, so apply it right away; the
        // refresh reconciles positions and anything else that moved. Unless
        // this device has since put the row back (an undo whose restore is
        // still queued): the event is the late echo of the delete it undid.
        if (itemId != null &&
            await _db.pendingOpCountForEntity('restoreItem', itemId) == 0) {
          await (_db.delete(_db.listItemsTable)
                ..where((t) => t.id.equals(itemId)))
              .go();
          await _patchListPreviewFromLocalItems(listId);
        }
        _sseRefreshes.schedule(listId);
    }
  }

  /// The live stream missed changes it cannot replay: refetch the household's
  /// lists (names, counts, previews, lists deleted elsewhere) and the items
  /// of every list of it this run has fetched.
  Future<void> _resync(String groupId) async {
    unawaited(refreshLists(groupId)
        .then<void>((_) {})
        .catchError((Object e, StackTrace st) => reportSilentFailure(e, st)));
    for (final listId in [..._itemsFetched]) {
      if (await _db.getListGroupId(listId) == groupId) {
        _sseRefreshes.schedule(listId);
      }
    }
  }

  /// Runs every coalesced SSE refresh now (including any queued behind an
  /// in-flight one) and returns once they have all completed.
  @visibleForTesting
  Future<void> flushPendingSseRefreshes() =>
      Future.wait([_sseRefreshes.flush(), _sseListRefreshes.flush()]);

  // ---------------------------------------------------------------------------
  // Mapping
  // ---------------------------------------------------------------------------

  ListsTableCompanion _toListsRow(ItemList list) {
    return ListsTableCompanion(
      id: Value(list.id),
      groupId: Value(list.groupId),
      name: Value(list.name),
      type: Value(list.type),
      itemCount: Value(list.itemCount),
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

      final purchasedAt = DateTime.now();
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
        final groceryRepo = _groceryRepo;
        if (promoted.justPromoted) {
          record.mintedCanonicalId = canonicalId;
          if (groceryRepo != null) {
            // One-time cross-device push of the alias (the canonical itself
            // syncs via the recordPurchase op below). Sent with the next drain
            // rather than now, so undoing this tick can still take the
            // promotion back; best-effort, offline is swallowed.
            _pendingAliasUploads[canonicalId] =
                () => groceryRepo.uploadCorrection(
                      groupId: groupId,
                      rawText: promoted.normalizedName,
                      canonicalItemId: canonicalId,
                    );
          }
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
    // have heard of it (its alias upload has not gone out). Once it has, the
    // minted item stays and only the tally is counted down.
    final minted = record.mintedCanonicalId;
    final keepPromotion = minted != null &&
        _groceryRepo != null &&
        _pendingAliasUploads.remove(minted) == null;
    if (minted != null && !keepPromotion) {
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

  /// Sends the alias uploads promotions queued (see [_pendingAliasUploads]).
  /// Best-effort, like the upload always was.
  void _sendPendingAliasUploads() {
    if (_pendingAliasUploads.isEmpty) return;
    final uploads = _pendingAliasUploads.values.toList();
    _pendingAliasUploads.clear();
    for (final upload in uploads) {
      unawaited(Future(upload).catchError((Object _) {}));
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

  Future<void> _hydrateMissingListPreviews(List<ItemList> lists) async {
    for (final list in lists) {
      if (list.itemPreview.isNotEmpty) continue;
      if (list.itemCount == 0) continue;

      try {
        final localRows = await _db.getItemsByListOnce(list.id);
        if (localRows.isNotEmpty) {
          await _patchListPreviewFromRows(list.id, localRows);
          continue;
        }

        final remoteItems = await ResponseCacheInterceptor.liveOnly(
          () => _remote.listItems(
            list.id,
            limit: _listCardPreviewLines,
            offset: 0,
          ),
        );
        if (remoteItems.isEmpty) continue;

        await _db.upsertListItemsRows(remoteItems.map(_toListItemsRow));
        await _patchListPreviewFromItems(
          list.id,
          remoteItems,
          itemCount: list.itemCount,
        );
      } catch (_) {
        // Preview hydration is best-effort. The list itself has already loaded.
      }
    }
  }

  Future<void> _patchListPreviewFromLocalItems(String listId) async {
    final rows = await _db.getItemsByListOnce(listId);
    await _patchListPreviewFromRows(listId, rows);
  }

  Future<void> _patchListPreviewFromRows(
    String listId,
    List<ListItemsTableData> rows,
  ) async {
    final items = rows.map(_toListItem).toList();
    await _patchListPreviewFromItems(listId, items, itemCount: rows.length);
  }

  Future<void> _patchListPreviewFromItems(
    String listId,
    List<ListItem> items, {
    int? itemCount,
  }) async {
    final groupId = await _db.getListGroupId(listId);
    if (groupId == null) return;

    final lists = await _db.getListsByGroupOnce(groupId);
    ListsTableData? existing;
    for (final row in lists) {
      if (row.id == listId) {
        existing = row;
        break;
      }
    }
    if (existing == null) return;

    items.sort((a, b) {
      final byPos = a.position.compareTo(b.position);
      return byPos != 0 ? byPos : a.id.compareTo(b.id);
    });

    final preview = items
        .map((item) => item.name.trim())
        .where((name) => name.isNotEmpty)
        .take(_listCardPreviewLines)
        .toList();

    await _db.upsertListsRows([
      ListsTableCompanion(
        id: Value(existing.id),
        groupId: Value(existing.groupId),
        name: Value(existing.name),
        type: Value(existing.type),
        itemCount: Value(itemCount ?? existing.itemCount),
        itemPreviewJson: Value(jsonEncode(preview)),
        createdAt: Value(existing.createdAt),
        updatedAt: Value(existing.updatedAt),
      ),
    ]);
  }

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

/// See [ListRepository._pendingListWrites].
typedef _PendingListWrites = ({
  Set<String> itemIds,
  bool clearsAll,
  bool clearsChecked,
  bool reorders,
});
