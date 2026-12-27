import 'dart:async';

import 'package:dio/dio.dart';

import 'package:mitlist/models/finance_models.dart' as finance;
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/list_repository.dart'
    show sendListOpsOneByOne;
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/services/chore_service.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/services/connectivity_service.dart';
import 'package:mitlist/services/finance_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/list_service.dart';
import 'package:mitlist/services/pinwall_service.dart';
import 'package:mitlist/services/token_store.dart';

// ---------------------------------------------------------------------------
// FakeConnectivityService
// ---------------------------------------------------------------------------

/// Controllable stand-in for [ConnectivityService].
///
/// Call [setOnline] to push a value to [onStatusChange] and to change the
/// result returned by [isOnline].
class FakeConnectivityService implements ConnectivityService {
  final _controller = StreamController<bool>.broadcast();
  bool _online;

  FakeConnectivityService({bool initiallyOnline = true})
      : _online = initiallyOnline;

  void setOnline(bool value) {
    _online = value;
    _controller.add(value);
  }

  @override
  Stream<bool> get onStatusChange => _controller.stream;

  @override
  Future<bool> isOnline({bool forceProbe = false}) async => _online;

  @override
  bool get isKnownOffline => !_online;

  /// No-op: the fake has no cache or failure streak to clear, and tests drive
  /// the state directly through [setOnline].
  @override
  void reset() {}

  /// No-op for the same reason.
  @override
  void reportRequestOutcome({required bool reachable}) {}

  /// Set directly by a test standing in for a server's `Retry-After`.
  @override
  Duration? serverAskedToWait;

  @override
  void reportRetryAfter(Duration wait) => serverAskedToWait = wait;

  /// No-op: a test that wants a "read again" drives the live stream itself.
  @override
  void reportReadMissed() {}

  @override
  Stream<void> get onReadsMissed => const Stream.empty();

  @override
  void dispose() {
    _controller.close();
  }
}

// ---------------------------------------------------------------------------
// FakeFinanceService
// ---------------------------------------------------------------------------

/// Records calls, returns canned responses, and can be made to throw on demand.
class FakeFinanceService implements FinanceService {
  final List<finance.CreateExpenseRequest> createCalls = [];
  final List<UpdateExpenseCall> updateCalls = [];
  final List<String> deleteCalls = [];

  /// Settlements the server will return. Null keeps [listSettlements]
  /// throwing, which is how the offline paths are exercised.
  List<finance.Settlement>? settlements;

  /// Server id handed back by [createGroupSettlement].
  String serverSettlementId = 'server-settlement-1';

  /// Confirms and declines the server received, as `confirm:<id>` and
  /// `decline:<id>`. [respondError], when set, is what it answers instead;
  /// [respondGate], when set, holds every answer until it completes.
  final List<String> respondCalls = [];
  Exception? respondError;
  Future<void>? respondGate;

  @override
  Future<finance.Settlement> confirmSettlement(String settlementId,
          {String? idempotencyKey}) =>
      _respond(settlementId, approve: true);

  @override
  Future<finance.Settlement> declineSettlement(String settlementId,
          {String? idempotencyKey}) =>
      _respond(settlementId, approve: false);

  Future<finance.Settlement> _respond(String id,
      {required bool approve}) async {
    if (respondGate != null) await respondGate;
    respondCalls.add('${approve ? 'confirm' : 'decline'}:$id');
    final error = respondError;
    if (error != null) throw error;
    final s = settlements!.firstWhere((s) => s.id == id);
    return finance.Settlement(
      id: s.id,
      groupId: s.groupId,
      fromUserId: s.fromUserId,
      toUserId: s.toUserId,
      amount: s.amount,
      status: approve
          ? finance.SettlementStatus.confirmed
          : finance.SettlementStatus.declined,
      createdBy: s.createdBy,
      respondedAt: DateTime.utc(2026, 1, 2),
      createdAt: s.createdAt,
    );
  }

  final List<finance.CreateSettlementRequest> settlementCreateCalls = [];

  @override
  Future<List<finance.Settlement>> listSettlements(
    String groupId, {
    int limit = 50,
    int offset = 0,
  }) async {
    final s = settlements;
    if (s == null) throw StateError('offline: listSettlements');
    return s;
  }

  @override
  Future<finance.Settlement> createGroupSettlement(
      String groupId, finance.CreateSettlementRequest req,
      {String? idempotencyKey}) async {
    settlementCreateCalls.add(req);
    return finance.Settlement(
      id: serverSettlementId,
      groupId: groupId,
      fromUserId: req.fromUserId,
      toUserId: req.toUserId,
      amount: req.amount,
      status: finance.SettlementStatus.pending,
      createdBy: req.fromUserId,
      createdAt: DateTime.utc(2026, 1, 1),
    );
  }

  /// When non-null, the next [createExpense] call will throw this exception.
  Exception? throwOnCreate;

  /// When non-null, the next [updateExpense] call will throw this exception.
  Exception? throwOnUpdate;

  /// Server ID returned by [createExpense] (default: a fixed UUID).
  String serverExpenseId = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';

  /// Splits [createExpense] and [updateExpense] answer with. Null: an older
  /// server, whose answer has none.
  List<finance.Split>? answerSplits;

  @override
  Future<finance.Expense> createExpense(finance.CreateExpenseRequest req,
      {String? idempotencyKey}) async {
    createCalls.add(req);
    if (throwOnCreate != null) {
      final err = throwOnCreate!;
      throwOnCreate = null;
      throw err;
    }
    return finance.Expense(
      id: serverExpenseId,
      groupId: req.groupId,
      payerId: req.payerId,
      amount: req.amount,
      baseAmount: req.baseAmount,
      fxRate: req.fxRate,
      description: req.description,
      category: req.category,
      currency: req.currency,
      notes: req.notes,
      date: req.date,
      createdAt: DateTime.utc(2026, 1, 1),
      splits: answerSplits,
    );
  }

  @override
  Future<finance.Expense> updateExpense(
      String id, finance.UpdateExpenseRequest req,
      {String? idempotencyKey}) async {
    updateCalls.add(UpdateExpenseCall(id, req));
    if (throwOnUpdate != null) {
      final err = throwOnUpdate!;
      throwOnUpdate = null;
      throw err;
    }
    return finance.Expense(
      id: id,
      groupId: 'group-1',
      payerId: req.payerId ?? 'payer-1',
      amount: req.amount ?? 0,
      baseAmount: req.baseAmount ?? req.amount ?? 0,
      fxRate: req.fxRate ?? 1.0,
      description: req.description ?? '',
      category: req.category ?? 'other',
      currency: req.currency ?? 'USD',
      notes: req.notes ?? '',
      date: req.date ?? DateTime.utc(2026, 1, 1),
      createdAt: DateTime.utc(2026, 1, 1),
      splits: answerSplits,
    );
  }

  @override
  Future<void> deleteExpense(String id, {String? idempotencyKey}) async {
    deleteCalls.add(id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
      '${invocation.memberName} not implemented on FakeFinanceService');
}

class UpdateExpenseCall {
  final String id;
  final finance.UpdateExpenseRequest req;
  UpdateExpenseCall(this.id, this.req);
}

// ---------------------------------------------------------------------------
// FakeListService
// ---------------------------------------------------------------------------

/// Records calls, returns canned responses, and can be made to throw on demand.
class FakeListService implements ListService {
  final List<CreateItemCall> createItemCalls = [];
  final List<UpdateItemCall> updateItemCalls = [];
  final List<String> deleteItemCalls = [];
  final List<ReorderItemsCall> reorderItemsCalls = [];
  final List<AddItemAmountCall> addItemAmountCalls = [];
  final List<ClearItemsCall> clearItemsCalls = [];
  final List<({String groupId, List<Map<String, dynamic>> events})>
      groceryPurchaseCalls = [];

  /// Cumulative server-side quantity per (list|name|unit), so [addItemAmount]
  /// echoes additive merge semantics like the real endpoint.
  final Map<String, double> _amountByKey = {};

  Exception? throwOnCreateItem;

  /// When non-null, the next [reorderItems] call will throw this exception.
  Exception? throwOnReorderItems;

  /// Prefix used when constructing the server ID for [createItem].
  String serverItemIdPrefix = 'server-item-';
  int _counter = 0;

  /// Items returned by [listItems]. Set this in tests that need a seeded server
  /// response (e.g. to exercise the restore-pending path after a refresh).
  List<ListItem> itemsToReturn = const [];

  /// Number of [listItems] calls, so tests can assert on refetch coalescing.
  int listItemsCalls = 0;

  /// When set, [updateItem] parks until the completer resolves. Lets a test
  /// hold a sync in flight while it queues more work behind it.
  Completer<void>? updateItemGate;

  /// Number of [sendListOps] requests.
  int listOpsRequests = 0;

  /// Runs each op through this fake's own single-op methods, as the server
  /// runs a batch.
  @override
  Future<List<ListOpOutcome>> sendListOps(List<ListOp> ops) {
    listOpsRequests++;
    return sendListOpsOneByOne(this, ops);
  }

  @override
  Future<ListItem> createItem(String listId, CreateListItemRequest req,
      {String? idempotencyKey}) async {
    createItemCalls.add(CreateItemCall(listId, req));
    if (throwOnCreateItem != null) {
      final err = throwOnCreateItem!;
      throwOnCreateItem = null;
      throw err;
    }
    _counter++;
    final now = DateTime.utc(2026, 1, 1);
    return ListItem(
      id: '$serverItemIdPrefix$_counter',
      listId: listId,
      name: req.name,
      quantity: req.quantity,
      unit: req.unit,
      note: req.note,
      canonicalItemId: req.canonicalItemId,
      checked: false,
      position: 0,
      createdAt: now,
      updatedAt: now,
    );
  }

  @override
  Future<ListItem> updateItem(
      String listId, String itemId, UpdateListItemRequest req,
      {String? idempotencyKey}) async {
    updateItemCalls.add(UpdateItemCall(listId, itemId, req));
    final gate = updateItemGate;
    if (gate != null) await gate.future;
    final now = DateTime.utc(2026, 1, 1);
    return ListItem(
      id: itemId,
      listId: listId,
      name: req.name ?? 'Updated',
      quantity: req.quantity ?? 1,
      unit: req.unit ?? '',
      checked: req.checked ?? false,
      position: req.position ?? 0,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// The open line of the server's an added amount goes onto; a new one when
  /// null.
  ({String id, double quantity})? amountGoesOnto;

  @override
  Future<ListItem> addItemAmount(String listId, AddListItemAmountRequest req,
      {String? idempotencyKey}) async {
    addItemAmountCalls.add(AddItemAmountCall(listId, req));
    final key = '$listId|${req.name}|${req.unit}';
    final total = (_amountByKey[key] ?? 0) + req.amount;
    _amountByKey[key] = total;
    _counter++;
    final now = DateTime.utc(2026, 1, 1);
    return ListItem(
      id: amountGoesOnto?.id ?? '$serverItemIdPrefix$_counter',
      listId: listId,
      name: req.name,
      quantity: (amountGoesOnto?.quantity ?? 0) + total,
      unit: req.unit,
      note: req.note,
      checked: false,
      position: 0,
      createdAt: now,
      updatedAt: now,
    );
  }

  @override
  Future<void> deleteItem(String listId, String itemId,
      {String? idempotencyKey}) async {
    deleteItemCalls.add(itemId);
  }

  /// Item ids sent to [restoreItem], in order.
  final List<String> restoreItemCalls = [];

  /// When set, [restoreItem] fails with this HTTP status, as a server that
  /// predates the restore route does (404 or 405).
  int? restoreItemStatus;

  /// Rows [restoreItem] answers with, by id (the server's copy of a deleted
  /// item). Unknown ids get a placeholder row.
  final Map<String, ListItem> restorableItems = {};

  @override
  Future<ListItem> restoreItem(String listId, String itemId,
      {String? idempotencyKey}) async {
    restoreItemCalls.add(itemId);
    final status = restoreItemStatus;
    if (status != null) {
      final options = RequestOptions(path: '/lists/$listId/items/$itemId');
      throw apiException(DioException(
        requestOptions: options,
        response: Response(requestOptions: options, statusCode: status),
        type: DioExceptionType.badResponse,
      ));
    }
    final known = restorableItems[itemId];
    if (known != null) return known;
    return ListItem(
      id: itemId,
      listId: listId,
      name: 'Restored',
      quantity: 1,
      unit: '',
      checked: false,
      position: 0,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 2, 1),
    );
  }

  @override
  Future<void> reorderItems(String listId, ReorderItemsRequest req,
      {String? idempotencyKey}) async {
    reorderItemsCalls.add(ReorderItemsCall(listId, req.itemIds));
    if (throwOnReorderItems != null) {
      final err = throwOnReorderItems!;
      throwOnReorderItems = null;
      throw err;
    }
  }

  @override
  Future<Map<String, dynamic>> clearItems(
    String listId, {
    bool onlyChecked = false,
    String? idempotencyKey,
  }) async {
    clearItemsCalls.add(ClearItemsCall(listId, onlyChecked));
    return {'cleared': true};
  }

  @override
  Future<List<ListItem>> listItems(String listId,
      {int limit = 50, int offset = 0}) async {
    listItemsCalls++;
    return itemsToReturn.skip(offset).take(limit).toList();
  }

  @override
  Future<void> recordGroceryPurchases(
      String groupId, List<Map<String, dynamic>> events,
      {String? idempotencyKey}) async {
    groceryPurchaseCalls.add((groupId: groupId, events: events));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
      '${invocation.memberName} not implemented on FakeListService');
}

class ClearItemsCall {
  final String listId;
  final bool onlyChecked;
  ClearItemsCall(this.listId, this.onlyChecked);
}

class ReorderItemsCall {
  final String listId;
  final List<String> itemIds;
  ReorderItemsCall(this.listId, this.itemIds);
}

class CreateItemCall {
  final String listId;
  final CreateListItemRequest req;
  CreateItemCall(this.listId, this.req);
}

class AddItemAmountCall {
  final String listId;
  final AddListItemAmountRequest req;
  AddItemAmountCall(this.listId, this.req);
}

class UpdateItemCall {
  final String listId;
  final String itemId;
  final UpdateListItemRequest req;
  UpdateItemCall(this.listId, this.itemId, this.req);
}

// ---------------------------------------------------------------------------
// FakeTokenStore
// ---------------------------------------------------------------------------

/// In-memory [TokenStore] for use in tests. No platform dependencies.
class FakeTokenStore implements TokenStore {
  String? _accessToken;
  String? _refreshToken;

  @override
  Future<String?> getAccessToken() async => _accessToken;

  @override
  Future<String?> getRefreshToken() async => _refreshToken;

  @override
  Future<void> save({
    required String accessToken,
    required String refreshToken,
  }) async {
    _accessToken = accessToken;
    _refreshToken = refreshToken;
  }

  @override
  Future<void> clear() async {
    _accessToken = null;
    _refreshToken = null;
  }
}

// ---------------------------------------------------------------------------
// FakeGroupService
// ---------------------------------------------------------------------------

/// Minimal fake for [GroupService] that records [joinGroup] calls and can be
/// made to throw on demand.
class FakeGroupService implements GroupService {
  final List<JoinGroupRequest> joinCalls = [];

  /// When non-null, the next [joinGroup] call will throw this exception.
  Exception? throwOnJoin;

  /// The [Group] returned by [joinGroup] (when not throwing).
  Group joinResult = Group(
    id: 'group-fake-1',
    name: 'Test Household',
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );

  /// Number of times [listGroups] has been called.
  int listCalls = 0;

  /// When non-null, [listGroups] throws this (simulates being offline).
  Exception? throwOnList;

  /// The list returned by [listGroups] when not throwing.
  List<Group> listResult = const [];

  /// Full override of [listGroups]'s result, for tests that need to control
  /// *timing* rather than content — e.g. a request that never completes, which
  /// is how a cache-first read proves it is not waiting on the network.
  Future<List<Group>> Function()? listOverride;

  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async {
    listCalls++;
    if (listOverride != null) return listOverride!();
    if (throwOnList != null) throw throwOnList!;
    return listResult;
  }

  /// Codes passed to [previewInvite].
  final List<String> previewCalls = [];

  /// When non-null, [previewInvite] throws this.
  Exception? throwOnPreview;

  /// The preview returned by [previewInvite] when not throwing.
  InvitePreview previewResult = InvitePreview(
    code: 'ABCD-1234',
    groupId: 'group-fake-1',
    groupName: 'Test Household',
    memberCount: 3,
    expiresAt: DateTime.utc(2030, 1, 1),
    status: InviteStatus.valid,
  );

  @override
  Future<InvitePreview> previewInvite(String code) async {
    previewCalls.add(code);
    if (throwOnPreview != null) throw throwOnPreview!;
    return previewResult;
  }

  @override
  Future<Group> joinGroup(JoinGroupRequest request) async {
    joinCalls.add(request);
    if (throwOnJoin != null) {
      final err = throwOnJoin!;
      throwOnJoin = null;
      throw err;
    }
    return joinResult;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
      '${invocation.memberName} not implemented on FakeGroupService');
}

// ---------------------------------------------------------------------------
// FakeChoreService
// ---------------------------------------------------------------------------

/// Minimal fake for [ChoreService]. Every method throws by default, simulating
/// an offline device — exactly the condition under which the repository's
/// optimistic cache patches must survive (the swallowed drain/refresh can't
/// overwrite them).
class FakeChoreService implements ChoreService {
  /// Chores the server will return from [listCurrentChores]. Left null to keep
  /// the "everything throws" offline behaviour the older tests rely on.
  List<CurrentChore>? currentChores;

  /// When set, [createChore] succeeds and returns a chore carrying this id.
  String? createdChoreId;

  final List<CreateChoreRequest> createCalls = [];

  @override
  Future<List<CurrentChore>> listCurrentChores(
    String groupId, {
    int limit = 100,
    int offset = 0,
    int dueSoonDays = 7,
  }) async {
    final chores = currentChores;
    if (chores == null) throw StateError('offline: listCurrentChores');
    return chores;
  }

  @override
  Future<Chore> createChore(CreateChoreRequest req,
      {String? idempotencyKey}) async {
    final id = createdChoreId;
    if (id == null) throw StateError('offline: createChore');
    createCalls.add(req);
    final now = DateTime.now();
    return Chore(
      id: id,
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
      createdAt: now,
      updatedAt: now,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

// ---------------------------------------------------------------------------
// FakePinwallService
// ---------------------------------------------------------------------------

/// Minimal fake for [PinwallService]; all methods throw (offline). The
/// offline-first create/delete paths never touch it synchronously.
class FakePinwallService implements PinwallService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

// ---------------------------------------------------------------------------
// DioException helper
// ---------------------------------------------------------------------------

DioException fakeDioException({int statusCode = 500, Object? data}) {
  return DioException(
    requestOptions: RequestOptions(path: '/fake'),
    response: Response(
      requestOptions: RequestOptions(path: '/fake'),
      statusCode: statusCode,
      data: data ?? {'detail': 'server error'},
    ),
    type: DioExceptionType.badResponse,
  );
}

/// A [FakeListService] whose list items cannot be read: the rows a test
/// wrote to the device are what there is.
class OfflineItemsListService extends FakeListService {
  @override
  Future<List<ListItem>> listItems(String listId,
          {int limit = 50, int offset = 0}) async =>
      throw StateError('offline');
}
