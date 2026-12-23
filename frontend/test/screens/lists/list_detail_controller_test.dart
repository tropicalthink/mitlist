import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/attachment_models.dart';
import 'package:mitlist/models/list_item_photo_models.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/finance_models.dart' show CreateExpenseRequest;
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/attachment_provider.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/grocery_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/repositories/grocery_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/screens/lists/list_detail_controller.dart';
import 'package:mitlist/services/attachment_service.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/household_prior_service.dart';
import 'package:mitlist/services/list_service.dart';
import 'package:mitlist/services/restock_service.dart';
import 'package:mitlist/services/scan/bundled_grocery_suggestion_service.dart';
import 'package:mitlist/services/scan/canonical_link_service.dart';
import 'package:mitlist/services/scan/grocery_suggestion_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/utils/list_line_match.dart';
import 'package:mitlist/widgets/attachment_image.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';

import '../../support/fakes.dart';
import '../../support/frame_clock.dart';
import '../../support/grocery_seed_test_helper.dart';

class _CapturingGrocerySuggestions extends GrocerySuggestionService {
  _CapturingGrocerySuggestions(super.db)
      : super(prior: HouseholdPriorService(db));

  GrocerySuggestionContext? lastContext;
  List<String>? lastContextIds;

  @override
  Future<List<GrocerySuggestion>> suggest(
    String query,
    String groupId, {
    required GrocerySuggestionContext suggestionContext,
    List<String> listContextIds = const [],
    int limit = 8,
  }) async {
    lastContext = suggestionContext;
    lastContextIds = [...listContextIds];
    return const [];
  }
}

class _CapturingRestock extends RestockService {
  _CapturingRestock(super.db) : super(prior: HouseholdPriorService(db));

  var calls = 0;
  List<String>? lastContextIds;

  @override
  Future<List<RestockSuggestion>> next({
    required String groupId,
    Set<String> currentItemNames = const {},
    Set<String> currentCanonicalIds = const {},
    List<String> listContextIds = const [],
    int limit = 8,
  }) async {
    calls++;
    lastContextIds = [...listContextIds];
    return const [];
  }
}

class _FakeBundledSuggestions extends BundledGrocerySuggestionService {
  @override
  Future<List<GrocerySuggestion>> suggest(
    String query, {
    int limit = 8,
  }) async {
    return const [
      GrocerySuggestion(
        canonicalItemId: 'milk',
        name: 'Milk',
        category: 'dairy',
        unit: 'l',
      ),
    ];
  }
}

class _ControlledBundledSuggestions extends BundledGrocerySuggestionService {
  final Completer<List<GrocerySuggestion>> completer = Completer();

  @override
  Future<List<GrocerySuggestion>> suggest(
    String query, {
    int limit = 8,
  }) =>
      completer.future;
}

class _UnusedListService implements ListService {
  /// Called from `dispose` whenever the session added (or restored) an item.
  @override
  Future<void> flushListNotifications(String listId) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
        '${invocation.memberName} not implemented on _UnusedListService',
      );
}

class _ControlledListRepository implements ListRepository {
  _ControlledListRepository({
    this.cachedItems = const [],
    this.cachedGroupId,
    this.cachedListType = 'shopping',
    this.refreshGate,
    this.refreshError,
    this.deleteError,
    this.reorderError,
  });

  final List<ListItem> cachedItems;
  final String? cachedGroupId;
  final String? cachedListType;
  final Completer<void>? refreshGate;
  final Error? refreshError;
  int? cachedItemCount;
  final Error? deleteError;
  final Error? reorderError;
  int refreshCalls = 0;
  int createCalls = 0;
  final List<UpdateListItemRequest> updates = [];
  final List<String> amountAdds = [];

  @override
  Stream<List<ListItem>> watchItemsByList(String listId) =>
      Stream.value(cachedItems);

  @override
  Future<List<ListItem>> getItemsByListOnce(String listId) async => cachedItems;

  @override
  Future<({ItemList? list, List<ListItem> items})> getListWithItemsOnce(
      String listId) async {
    final groupId = cachedGroupId;
    return (
      list: groupId == null
          ? null
          : ItemList(
              id: listId,
              groupId: groupId,
              name: '',
              type: cachedListType ?? 'shopping',
              itemCount: cachedItemCount,
              createdAt: DateTime.utc(2026, 1, 1),
              updatedAt: DateTime.utc(2026, 1, 1),
            ),
      items: cachedItems,
    );
  }

  @override
  Future<void> refreshListDetail(String listId) async {
    refreshCalls++;
    await refreshGate?.future;
    if (refreshError case final error?) throw error;
  }

  @override
  Future<ListItem> createItemOfflineFirst(
    String listId,
    CreateListItemRequest req, {
    bool deferImmediateSync = false,
    String? addedBy,
  }) async {
    createCalls++;
    return ListItem(
      id: 'created-$createCalls',
      listId: listId,
      name: req.name,
      quantity: 1,
      unit: '',
      checked: false,
      position: cachedItems.length,
      canonicalItemId: req.canonicalItemId,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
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
    amountAdds.add(name);
    // Like the real repository: an open line of the same words and unit is
    // topped up in place; a ticked one takes no amount.
    final line = matchingLine(
      cachedItems.where((item) => !item.checked),
      name,
      unit: unit,
    );
    return ListItem(
      id: line?.id ?? 'amount-${amountAdds.length}',
      listId: listId,
      name: name,
      quantity: (line?.quantity ?? 0) + amount,
      unit: unit,
      checked: false,
      position: cachedItems.length,
      canonicalItemId: canonicalItemId,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  Future<ListItem> updateItemOfflineFirst(
    String listId,
    String itemId,
    UpdateListItemRequest req,
  ) async {
    updates.add(req);
    final existing = cachedItems.firstWhere((item) => item.id == itemId);
    return ListItem(
      id: existing.id,
      listId: existing.listId,
      name: existing.name,
      quantity: existing.quantity,
      unit: existing.unit,
      checked: req.checked ?? existing.checked,
      position: req.position ?? existing.position,
      canonicalItemId: existing.canonicalItemId,
      createdAt: existing.createdAt,
      updatedAt: DateTime.utc(2026, 1, 2),
    );
  }

  @override
  void triggerAutoSync() {}

  @override
  Future<void> deleteItemOfflineFirst(String listId, String itemId) async {
    if (deleteError case final error?) throw error;
  }

  @override
  Future<void> reorderItemsOfflineFirst(
    String listId,
    List<String> itemIdsInOrder,
  ) async {
    if (reorderError case final error?) throw error;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
        '${invocation.memberName} not implemented on _ControlledListRepository',
      );
}

ListItem _item(
  String id,
  int position, {
  bool checked = false,
  String? canonicalItemId,
  String? name,
  String unit = '',
}) {
  final now = DateTime.utc(2026, 1, 1);
  return ListItem(
    id: id,
    listId: 'list-1',
    name: name ?? 'Item $id',
    quantity: 1,
    unit: unit,
    checked: checked,
    position: position,
    canonicalItemId: canonicalItemId,
    createdAt: now,
    updatedAt: now,
  );
}

/// Builds a loaded controller over [repo] with every async suggestion source
/// stubbed out, so the assertions below see only what the controller itself
/// contributes.
Future<ListDetailController> _loadedController(
  WidgetTester tester,
  _ControlledListRepository repo, {
  BundledGrocerySuggestionService? bundled,
}) async {
  ListDetailController? controller;
  await tester.pumpWidget(ProviderScope(
    overrides: [
      grocerySeedProvider.overrideWith((ref) async {}),
      listServiceProviderAsync
          .overrideWith((ref) async => _UnusedListService()),
      listRepositoryProvider.overrideWith((ref) async => repo),
      authServiceProviderAsync.overrideWith((ref) async => _NoSavedUser()),
      if (bundled != null)
        bundledGrocerySuggestionServiceProvider.overrideWithValue(bundled),
    ],
    child: MaterialApp(
      home: Consumer(builder: (context, ref, _) {
        controller ??= ListDetailController(ref: ref, listId: 'list-1');
        return const SizedBox.shrink();
      }),
    ),
  ));
  addTearDown(() => controller?.dispose());
  await controller!.load();
  return controller!;
}

/// Recognising waits, as it does in a browser still unpacking the catalog.
class _SlowLinks extends _NoLinks {
  final asked = Completer<void>();
  final answer = Completer<String?>();

  @override
  Future<String?> resolveHighConfidence(
    String itemName,
    String groupId, {
    List<String> listContext = const [],
    Object? context,
  }) {
    if (!asked.isCompleted) asked.complete();
    return answer.future;
  }
}

class _NoLinks implements CanonicalLinkService {
  @override
  Future<String?> resolveHighConfidence(
    String itemName,
    String groupId, {
    List<String> listContext = const [],
    Object? context,
  }) async =>
      null;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
        '${invocation.memberName} not implemented on _NoLinks',
      );
}

class _Links extends _NoLinks {
  _Links(this.known);
  final Map<String, String> known;

  @override
  Future<String?> resolveHighConfidence(
    String itemName,
    String groupId, {
    List<String> listContext = const [],
    Object? context,
  }) async =>
      known[itemName];
}

class _NoBundledSuggestions extends BundledGrocerySuggestionService {
  @override
  Future<List<GrocerySuggestion>> suggest(String query,
          {int limit = 8}) async =>
      const [];
}

/// [FakeListService] counting every photo request the list screen makes.
class _PhotoCountingService extends FakeListService {
  int photoFetches = 0;

  @override
  Future<Map<String, List<ListItemPhoto>>> listAllItemPhotos({
    required String groupId,
    required String listId,
  }) async {
    photoFetches++;
    return {};
  }

  @override
  Future<List<ListItemPhoto>> listItemPhotos({
    required String groupId,
    required String itemId,
  }) async {
    photoFetches++;
    return [];
  }

  @override
  Future<void> flushListNotifications(String listId) async {}

  @override
  Future<ItemList> getList(String id) async => ItemList(
        id: id,
        groupId: 'group-1',
        name: 'Groceries',
        type: 'shopping',
        itemCount: 2,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
}

class _SilentSse extends SseService {
  _SilentSse() : super(FakeTokenStore());

  @override
  Stream<SseEvent> get events => const Stream.empty();

  @override
  Future<void> connect(String groupId) async {}
}

const _latency = Duration(seconds: 1);

final _me = User(
  id: 'me',
  email: 'me@example.com',
  firstName: 'Mia',
  lastName: 'Lind',
  isActive: true,
  isVerified: true,
  isGuest: false,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

/// A device with no saved profile, offline.
class _NoSavedUser implements AuthService {
  @override
  User? get cachedMe => null;

  @override
  Future<User> getMe() async => throw StateError('offline');

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
        '${invocation.memberName} not implemented on _NoSavedUser',
      );
}

/// Signed in on this device before: the saved profile answers at once, the
/// server a second later.
class _SlowAuth implements AuthService {
  @override
  User? get cachedMe => _me;

  @override
  Future<User> getMe() => Future.delayed(_latency, () => _me);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
        '${invocation.memberName} not implemented on _SlowAuth',
      );
}

/// The household, a second away: Mia and Ana live there, Olle moved out.
class _SlowGroups implements GroupService {
  @override
  Future<Group> getGroup(String groupId) => Future.delayed(
        _latency,
        () => Group(
          id: groupId,
          name: 'Home',
          currency: 'EUR',
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      );

  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) =>
      Future.delayed(
        _latency,
        () => [
          const GroupMemberProfile(
              userId: 'me', displayName: 'Mia', role: 'admin'),
          const GroupMemberProfile(
              userId: 'ana', displayName: 'Ana', role: 'member'),
          GroupMemberProfile(
            userId: 'olle',
            displayName: 'Olle',
            role: 'member',
            leftAt: DateTime.utc(2026),
          ),
        ],
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
        '${invocation.memberName} not implemented on _SlowGroups',
      );
}

/// A line a trip's expense paid for.
const _paidLine = '55555555-5555-4555-8555-555555555555';

DioException _noAnswer() => DioException(
    requestOptions: RequestOptions(path: '/expenses'),
    type: DioExceptionType.connectionError);

/// The list's server, whose answer to the list itself waits for [gate], and
/// whose cost summary is a second away.
class _HeldListService extends _PhotoCountingService {
  _HeldListService([Future<void>? gate]) : _gate = gate ?? Future.value();

  final Future<void> _gate;
  int costSummaryCalls = 0;
  int generateCalls = 0;

  @override
  Future<Map<String, dynamic>> generateExpense(String listId,
      {String? description}) async {
    generateCalls++;
    return {'id': 'e-new', 'description': 'Groceries', 'amount': 450};
  }

  @override
  Future<ItemList> getList(String id) async {
    await _gate;
    return super.getList(id);
  }

  @override
  Future<Map<String, dynamic>> getCostSummary(String listId) {
    costSummaryCalls++;
    return Future.delayed(
      _latency,
      () => {'total_cents': 0, 'equal_share_cents': 0},
    );
  }
}

/// A list opened from this device's cache, its own refresh held by the
/// service and the household a second away.
Future<ListDetailController> _openedController(
  WidgetTester tester,
  _HeldListService service, {
  Map<String, int?> items = const {'a': null},
  AppDatabase? database,
  FinanceRepository? finance,
}) async {
  final db = database ??
      AppDatabase(drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ));
  addTearDown(db.close);
  final now = DateTime.utc(2026);
  await db.upsertListsRows([
    ListsTableCompanion(
      id: const drift.Value('list-1'),
      groupId: const drift.Value('group-1'),
      name: const drift.Value('Groceries'),
      type: const drift.Value('shopping'),
      createdAt: drift.Value(now),
      updatedAt: drift.Value(now),
    ),
  ]);
  var position = 0;
  final rows = [
    for (final MapEntry(key: id, value: cents) in items.entries)
      ListItem(
        id: id,
        listId: 'list-1',
        name: 'Item $id',
        quantity: 1,
        unit: '',
        checked: false,
        position: position++,
        priceCents: cents,
        createdAt: now,
        updatedAt: now,
      ),
  ];
  // The server has the same rows, so its refresh changes nothing.
  service.itemsToReturn = rows;
  await db.upsertListItemsRows([
    for (final item in rows)
      ListItemsTableCompanion(
        id: drift.Value(item.id),
        listId: drift.Value(item.listId),
        name: drift.Value(item.name),
        quantity: drift.Value(item.quantity),
        unit: drift.Value(item.unit),
        checked: drift.Value(item.checked),
        position: drift.Value(item.position),
        priceCents: drift.Value(item.priceCents),
        createdAt: drift.Value(item.createdAt),
        updatedAt: drift.Value(item.updatedAt),
      ),
  ]);
  final repo = ListRepository(db: db, remote: service, autoSync: false);
  ListDetailController? controller;
  await tester.pumpWidget(ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      if (finance != null)
        financeRepositoryProvider.overrideWith((ref) async => finance),
      grocerySeedProvider.overrideWith((ref) async {}),
      listServiceProviderAsync.overrideWith((ref) async => service),
      listRepositoryProvider.overrideWith((ref) async => repo),
      sseServiceProvider.overrideWithValue(_SilentSse()),
      authServiceProviderAsync.overrideWith((ref) async => _SlowAuth()),
      groupServiceProviderAsync.overrideWith((ref) async => _SlowGroups()),
      canonicalLinkServiceProvider.overrideWithValue(_NoLinks()),
      bundledGrocerySuggestionServiceProvider
          .overrideWithValue(_NoBundledSuggestions()),
    ],
    child: MaterialApp(
      home: Consumer(builder: (context, ref, _) {
        controller ??= ListDetailController(ref: ref, listId: 'list-1');
        return const SizedBox.shrink();
      }),
    ),
  ));
  addTearDown(() => controller?.dispose());
  unawaited(controller!.load());
  return controller!;
}

void main() {
  group('opening a list from the cache', () {
    testWidgets('an item added before the refresh answers records its author',
        (tester) async {
      final gate = Completer<void>();
      final controller = await _openedController(
        tester,
        _HeldListService(gate.future),
      );
      await pumpUntil(tester, () => controller.items.isNotEmpty);

      var added = false;
      unawaited(controller.addItem('Bread').then((_) => added = true));
      await pumpUntil(tester, () => added);

      expect(
        controller.items.singleWhere((i) => i.name == 'Bread').addedBy,
        'me',
      );
      gate.complete();
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets(
        'the roster and currency arrive one round trip after the refresh',
        (tester) async {
      final controller = await _openedController(
        tester,
        _HeldListService(Future.delayed(_latency)),
      );

      final rosterMs = await pumpUntil(
        tester,
        () =>
            controller.memberName('ana') != null &&
            controller.groupCurrency == 'EUR',
      );
      // ignore: avoid_print
      print('B7 list roster and currency: $rosterMs ms');

      expect(rosterMs, lessThanOrEqualTo(2 * _latency.inMilliseconds + 16));
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets(
        'the cost summary needs no request once the roster is known and '
        'splits over current members only', (tester) async {
      final service = _HeldListService();
      final controller = await _openedController(
        tester,
        service,
        items: const {'a': 450, 'b': 301},
      );
      await pumpUntil(tester, () => controller.memberName('ana') != null);

      Map<String, dynamic>? summary;
      unawaited(controller.getCostSummary().then((s) => summary = s));
      final openMs = await pumpUntil(tester, () => summary != null);
      // ignore: avoid_print
      print('B8 cost summary: $openMs ms, '
          '${service.costSummaryCalls} requests');

      expect(service.costSummaryCalls, 0);
      expect(summary, {'total_cents': 751, 'equal_share_cents': 376});
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('"Generate expense" with a trip expense still queued', () {
    late AppDatabase db;
    late FakeFinanceService server;
    late FinanceRepository money;
    late _HeldListService service;

    Future<ListDetailController> open(WidgetTester tester,
        {List<String> paidFor = const [_paidLine]}) async {
      db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
          closeStreamsSynchronously: true));
      server = FakeFinanceService();
      money = FinanceRepository(db: db, remote: server, autoSync: false);
      service = _HeldListService();
      await money.createExpenseOfflineFirst(CreateExpenseRequest(
        groupId: 'group-1',
        payerId: 'me',
        amount: 450,
        baseAmount: 450,
        description: 'Groceries',
        date: DateTime.utc(2026, 12, 20),
        listItemIds: paidFor,
      ));
      final controller = await _openedController(tester, service,
          items: const {_paidLine: 450}, database: db, finance: money);
      await pumpUntil(tester, () => controller.items.isNotEmpty);
      return controller;
    }

    Future<Object?> generate(
        WidgetTester tester, ListDetailController controller) async {
      Object? outcome;
      unawaited(controller
          .generateExpense()
          .then<void>((made) => outcome = made?.id)
          .catchError((Object e) {
        outcome = e;
      }));
      await pumpUntil(tester, () => outcome != null);
      await tester.pump(const Duration(seconds: 5));
      return outcome;
    }

    testWidgets('the trip expense goes first', (tester) async {
      final controller = await open(tester);
      expect(await generate(tester, controller), 'e-new');
      expect(server.createCalls.single.listItemIds, [_paidLine]);
      expect(service.generateCalls, 1);
    });

    testWidgets('the lines it charged know at once', (tester) async {
      final controller = await open(tester, paidFor: const []);
      expect(await generate(tester, controller), 'e-new');
      final rows = await tester.runAsync(() => db.getItemsByListOnce('list-1'));
      expect(rows!.map((r) => r.generatedExpenseId), ['e-new']);
    });

    testWidgets('one that cannot go out holds the charge back', (tester) async {
      final controller = await open(tester);
      server.throwOnCreate = _noAnswer();
      expect(await generate(tester, controller), isA<ListNotSyncedException>());
      expect(service.generateCalls, 0);
    });

    testWidgets('one that failed for good says so', (tester) async {
      final controller = await open(tester);
      await db.customUpdate('UPDATE outbox_ops SET attempt_count = 99');
      expect(await generate(tester, controller),
          isA<ListChangesFailedException>());
      expect(service.generateCalls, 0);
    });

    testWidgets('one for another list is none of its business', (tester) async {
      final controller = await open(tester,
          paidFor: const ['55555555-5555-4555-8555-555555555556']);
      server.throwOnCreate = _noAnswer();
      expect(await generate(tester, controller), 'e-new');
    });
  });

  testWidgets('bundled suggestions do not require resolved group metadata',
      (tester) async {
    ListDetailController? controller;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bundledGrocerySuggestionServiceProvider.overrideWithValue(
            _FakeBundledSuggestions(),
          ),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              controller ??= ListDetailController(
                ref: ref,
                listId: 'list-1',
                initialListName: 'Groceries',
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    addTearDown(() => controller?.dispose());

    expect(controller!.groupId, isNull);

    await controller!.refreshSuggestions('mil');

    expect(controller!.suggestions, hasLength(1));
    expect(controller!.suggestions.single.canonicalItemId, 'milk');
  });

  testWidgets('text changes invalidate an older query before debounce fires',
      (tester) async {
    final service = _ControlledBundledSuggestions();
    ListDetailController? controller;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bundledGrocerySuggestionServiceProvider.overrideWithValue(service),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              controller ??= ListDetailController(
                ref: ref,
                listId: 'list-1',
                initialListName: 'Groceries',
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    final oldQuery = controller!.refreshSuggestions('mi');
    controller!.refreshSuggestionsDebounced('mil');
    service.completer.complete(const [
      GrocerySuggestion(
        canonicalItemId: 'stale',
        name: 'Stale result',
        category: '',
        unit: '',
      ),
    ]);
    await oldQuery;

    final suggestions = controller!.suggestions;
    controller!.dispose();
    controller = null;
    expect(suggestions, isEmpty);
  });

  testWidgets('a list this device has not read yet is loading, not empty',
      (tester) async {
    final gate = Completer<void>();
    final repo = _ControlledListRepository(
      cachedItems: [],
      cachedGroupId: 'group-1',
      refreshGate: gate,
      refreshError: StateError('offline'),
    );
    ListDetailController? controller;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        grocerySeedProvider.overrideWith((ref) async {}),
        listServiceProviderAsync
            .overrideWith((ref) async => _UnusedListService()),
        listRepositoryProvider.overrideWith((ref) async => repo),
        authServiceProviderAsync.overrideWith((ref) async => _NoSavedUser()),
      ],
      child: MaterialApp(
        home: Consumer(builder: (context, ref, _) {
          controller ??= ListDetailController(ref: ref, listId: 'list-1');
          return const SizedBox.shrink();
        }),
      ),
    ));
    addTearDown(() => controller?.dispose());

    final load = controller!.load();
    await pumpUntil(tester, () => repo.refreshCalls == 1);
    expect(controller!.isLoading, isTrue);

    // It could not be read: the list still opens, to add to.
    gate.complete();
    await load;
    expect(controller!.isLoading, isFalse);
    expect(controller!.hasError, isFalse);
  });

  testWidgets('a list known to be empty opens empty, with no loading',
      (tester) async {
    final gate = Completer<void>();
    final repo = _ControlledListRepository(
      cachedItems: [],
      cachedGroupId: 'group-1',
      refreshGate: gate,
    )..cachedItemCount = 0;
    ListDetailController? controller;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        grocerySeedProvider.overrideWith((ref) async {}),
        listServiceProviderAsync
            .overrideWith((ref) async => _UnusedListService()),
        listRepositoryProvider.overrideWith((ref) async => repo),
        authServiceProviderAsync.overrideWith((ref) async => _NoSavedUser()),
      ],
      child: MaterialApp(
        home: Consumer(builder: (context, ref, _) {
          controller ??= ListDetailController(ref: ref, listId: 'list-1');
          return const SizedBox.shrink();
        }),
      ),
    ));
    addTearDown(() => controller?.dispose());

    final load = controller!.load();
    await pumpUntil(tester, () => repo.refreshCalls == 1);
    expect(controller!.isLoading, isFalse);
    gate.complete();
    await load;
  });

  testWidgets('cached content survives a failed refresh', (tester) async {
    final repo = _ControlledListRepository(
      cachedItems: [_item('a', 0)],
      cachedGroupId: 'group-1',
      refreshError: StateError('offline'),
    );
    ListDetailController? controller;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          grocerySeedProvider.overrideWith((ref) async {}),
          listServiceProviderAsync
              .overrideWith((ref) async => _UnusedListService()),
          listRepositoryProvider.overrideWith((ref) async => repo),
          authServiceProviderAsync.overrideWith((ref) async => _NoSavedUser()),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              controller ??= ListDetailController(
                ref: ref,
                listId: 'list-1',
                initialListName: 'Groceries',
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    addTearDown(() => controller?.dispose());

    await controller!.load();

    expect(controller!.hasError, isFalse);
    expect(controller!.items, hasLength(1));
    expect(controller!.consumeRefreshFailure(), isTrue);
    expect(controller!.consumeRefreshFailure(), isFalse);
  });

  testWidgets('concurrent refresh requests share one load', (tester) async {
    final gate = Completer<void>();
    final repo = _ControlledListRepository(
      refreshGate: gate,
      refreshError: StateError('offline'),
    );
    ListDetailController? controller;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          grocerySeedProvider.overrideWith((ref) async {}),
          listServiceProviderAsync
              .overrideWith((ref) async => _UnusedListService()),
          listRepositoryProvider.overrideWith((ref) async => repo),
          authServiceProviderAsync.overrideWith((ref) async => _NoSavedUser()),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              controller ??= ListDetailController(
                ref: ref,
                listId: 'list-1',
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    addTearDown(() => controller?.dispose());

    final first = controller!.load();
    final second = controller!.load();
    await tester.pump();
    expect(repo.refreshCalls, 1);

    gate.complete();
    await Future.wait([first, second]);
    expect(repo.refreshCalls, 1);
  });

  testWidgets('failed optimistic delete restores the item', (tester) async {
    final item = _item('a', 0);
    final repo = _ControlledListRepository(
      cachedItems: [item],
      cachedGroupId: 'group-1',
      refreshError: StateError('offline'),
      deleteError: StateError('database write failed'),
    );
    ListDetailController? controller;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          grocerySeedProvider.overrideWith((ref) async {}),
          listServiceProviderAsync
              .overrideWith((ref) async => _UnusedListService()),
          listRepositoryProvider.overrideWith((ref) async => repo),
          authServiceProviderAsync.overrideWith((ref) async => _NoSavedUser()),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              controller ??= ListDetailController(
                ref: ref,
                listId: 'list-1',
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    addTearDown(() => controller?.dispose());
    await controller!.load();

    await expectLater(controller!.deleteItem(item), throwsStateError);

    expect(controller!.items.map((value) => value.id), ['a']);
    expect(controller!.dirty, isFalse);
  });

  testWidgets('failed optimistic reorder restores positions', (tester) async {
    final repo = _ControlledListRepository(
      cachedItems: [_item('a', 0), _item('b', 1)],
      cachedGroupId: 'group-1',
      refreshError: StateError('offline'),
      reorderError: StateError('database write failed'),
    );
    ListDetailController? controller;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          grocerySeedProvider.overrideWith((ref) async {}),
          listServiceProviderAsync
              .overrideWith((ref) async => _UnusedListService()),
          listRepositoryProvider.overrideWith((ref) async => repo),
          authServiceProviderAsync.overrideWith((ref) async => _NoSavedUser()),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              controller ??= ListDetailController(
                ref: ref,
                listId: 'list-1',
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    addTearDown(() => controller?.dispose());
    await controller!.load();

    await expectLater(controller!.reorderOpen(0, 1), throwsStateError);

    expect(controller!.openItemsSorted.map((value) => value.id), ['a', 'b']);
    expect(controller!.dirty, isFalse);
  });

  testWidgets('shopping suggestions receive distinct unchecked canonical IDs',
      (tester) async {
    final db = memoryDb();
    addTearDown(db.close);
    final grocery = _CapturingGrocerySuggestions(db);
    final restock = _CapturingRestock(db);
    final repo = _ControlledListRepository(
      cachedItems: [
        _item('a', 0, canonicalItemId: 'milk'),
        _item('b', 1, checked: true, canonicalItemId: 'eggs'),
        _item('c', 2),
        _item('d', 3, canonicalItemId: 'milk'),
      ],
      cachedGroupId: 'group-1',
      cachedListType: 'shopping',
      refreshError: StateError('offline'),
    );
    ListDetailController? controller;

    await tester.pumpWidget(ProviderScope(
      overrides: [
        grocerySeedProvider.overrideWith((ref) async {}),
        listServiceProviderAsync
            .overrideWith((ref) async => _UnusedListService()),
        listRepositoryProvider.overrideWith((ref) async => repo),
        authServiceProviderAsync.overrideWith((ref) async => _NoSavedUser()),
        groceryRepositoryProvider.overrideWith(
          (ref) async => GroceryRepository(db: db, dio: Dio()),
        ),
        grocerySuggestionServiceProvider.overrideWithValue(grocery),
        restockServiceProvider.overrideWithValue(restock),
        bundledGrocerySuggestionServiceProvider.overrideWithValue(
          _FakeBundledSuggestions(),
        ),
      ],
      child: MaterialApp(
        home: Consumer(builder: (context, ref, _) {
          controller ??= ListDetailController(ref: ref, listId: 'list-1');
          return const SizedBox.shrink();
        }),
      ),
    ));
    addTearDown(() => controller?.dispose());
    await controller!.load();

    await controller!.refreshSuggestions('mi');
    expect(grocery.lastContext, GrocerySuggestionContext.shoppingList);
    expect(grocery.lastContextIds, ['milk']);

    await controller!.refreshSuggestions('');
    expect(restock.calls, 1);
    expect(restock.lastContextIds, ['milk']);
  });

  testWidgets('non-shopping lists use lexical-only mode and skip restock',
      (tester) async {
    final db = memoryDb();
    addTearDown(db.close);
    final grocery = _CapturingGrocerySuggestions(db);
    final restock = _CapturingRestock(db);
    final repo = _ControlledListRepository(
      cachedItems: [_item('a', 0, canonicalItemId: 'milk')],
      cachedGroupId: 'group-1',
      cachedListType: 'todo',
      refreshError: StateError('offline'),
    );
    ListDetailController? controller;

    await tester.pumpWidget(ProviderScope(
      overrides: [
        grocerySeedProvider.overrideWith((ref) async {}),
        listServiceProviderAsync
            .overrideWith((ref) async => _UnusedListService()),
        listRepositoryProvider.overrideWith((ref) async => repo),
        authServiceProviderAsync.overrideWith((ref) async => _NoSavedUser()),
        grocerySuggestionServiceProvider.overrideWithValue(grocery),
        restockServiceProvider.overrideWithValue(restock),
        bundledGrocerySuggestionServiceProvider.overrideWithValue(
          _FakeBundledSuggestions(),
        ),
      ],
      child: MaterialApp(
        home: Consumer(builder: (context, ref, _) {
          controller ??= ListDetailController(ref: ref, listId: 'list-1');
          return const SizedBox.shrink();
        }),
      ),
    ));
    addTearDown(() => controller?.dispose());
    await controller!.load();

    await controller!.refreshSuggestions('mi');
    expect(grocery.lastContext, GrocerySuggestionContext.nonShoppingList);
    await controller!.refreshSuggestions('');
    expect(restock.calls, 0);
  });

  testWidgets('re-adding a checked-off name unchecks it instead of duplicating',
      (tester) async {
    final repo = _ControlledListRepository(
      cachedItems: [
        _item('a', 0, name: 'Milk', checked: true),
        _item('b', 1, name: 'Bread'),
      ],
      // No group id on purpose: it would start the canonical backfill, which
      // wants the real grocery database and embedding isolate. None of the
      // behaviour below depends on it.
      refreshError: StateError('offline'),
    );
    final controller = await _loadedController(tester, repo);

    // Typed with different casing on purpose — the match is on the normalised
    // name, the way a user retypes a thing they bought last week.
    expect(await controller.addItem('milk'), AddItemOutcome.restored);

    expect(repo.createCalls, 0);
    expect(repo.updates, hasLength(1));
    expect(repo.updates.single.checked, isFalse);
    // Parked below the last row, where a fresh add would have landed.
    expect(repo.updates.single.position, 2);
  });

  testWidgets('re-adding a name that is still open leaves the list alone',
      (tester) async {
    final repo = _ControlledListRepository(
      cachedItems: [_item('a', 0, name: 'Milk')],
      refreshError: StateError('offline'),
    );
    final controller = await _loadedController(tester, repo);

    expect(await controller.addItem('Milk'), AddItemOutcome.alreadyOnList);

    expect(repo.createCalls, 0);
    expect(repo.updates, isEmpty);
  });

  testWidgets('an open row wins over a checked one with the same name',
      (tester) async {
    final repo = _ControlledListRepository(
      cachedItems: [
        _item('a', 0, name: 'Milk', checked: true),
        _item('b', 1, name: 'Milk'),
      ],
      refreshError: StateError('offline'),
    );
    final controller = await _loadedController(tester, repo);

    expect(await controller.addItem('milk'), AddItemOutcome.alreadyOnList);
    expect(repo.updates, isEmpty);
  });

  testWidgets('a bare add still matches a row that carries a unit',
      (tester) async {
    final repo = _ControlledListRepository(
      cachedItems: [_item('a', 0, name: 'Milk', unit: 'l', checked: true)],
      refreshError: StateError('offline'),
    );
    final controller = await _loadedController(tester, repo);

    expect(await controller.addItem('milk'), AddItemOutcome.restored);
    expect(repo.updates.single.checked, isFalse);
  });

  testWidgets('a quantity add tops up the existing row under its own spelling',
      (tester) async {
    final repo = _ControlledListRepository(
      cachedItems: [_item('a', 0, name: 'Milk', unit: 'l')],
      // No group id, so the write skips canonical enrichment — that path wants
      // a seeded grocery database this harness deliberately does not stand up.
      refreshError: StateError('offline'),
    );
    final controller = await _loadedController(tester, repo);

    expect(await controller.addItem('2 l MILK'), AddItemOutcome.increased);
    expect(repo.createCalls, 0);
    expect(repo.amountAdds, ['Milk']);
  });

  testWidgets('a new name is still created', (tester) async {
    final repo = _ControlledListRepository(
      cachedItems: [_item('a', 0, name: 'Milk', checked: true)],
      refreshError: StateError('offline'),
    );
    final controller = await _loadedController(tester, repo);

    expect(await controller.addItem('Bread'), AddItemOutcome.created);
    expect(repo.createCalls, 1);
    expect(repo.updates, isEmpty);
  });

  testWidgets('the composer offers checked-off rows first', (tester) async {
    final repo = _ControlledListRepository(
      cachedItems: [
        _item('a', 0, name: 'Almond milk'),
        _item('b', 1, name: 'Milk', checked: true),
      ],
      refreshError: StateError('offline'),
    );
    final controller = await _loadedController(
      tester,
      repo,
      bundled: _NoBundledSuggestions(),
    );

    await controller.refreshSuggestions('mil');
    final suggestions = controller.suggestions;
    expect(suggestions.map((s) => s.name), ['Milk', 'Almond milk']);
    expect(suggestions.every((s) => s.isOnList), isTrue);
    expect(suggestions.first.onListChecked, isTrue);
    expect(suggestions.last.onListChecked, isFalse);

    // An empty composer has nothing to re-add — those cards belong to restock.
    await controller.refreshSuggestions('');
    expect(controller.suggestions, isEmpty);
  });

  group('undo / redo', () {
    // (The resolver is stubbed: the real one waits on the grocery reference
    // database, which fake async never lets finish.)
    late AppDatabase db;
    late FakeListService remote;
    late ListRepository repo;
    const listId = 'list-1';

    ListItemsTableCompanion row(
      String id, {
      String? name,
      bool checked = false,
      int position = 0,
      double quantity = 1,
      String unit = '',
      String? canonicalItemId,
    }) =>
        ListItemsTableCompanion(
          id: drift.Value(id),
          listId: const drift.Value(listId),
          name: drift.Value(name ?? 'Item $id'),
          quantity: drift.Value(quantity),
          unit: drift.Value(unit),
          checked: drift.Value(checked),
          position: drift.Value(position),
          canonicalItemId: drift.Value(canonicalItemId),
          createdAt: drift.Value(DateTime.utc(2026, 1, 5)),
          updatedAt: drift.Value(DateTime.utc(2026, 1, 5)),
        );

    Future<ListDetailController> open(
      WidgetTester tester,
      List<ListItemsTableCompanion> rows, {
      CanonicalLinkService? links,
    }) async {
      db = AppDatabase(drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ));
      addTearDown(db.close);
      remote = FakeListService();
      repo = ListRepository(db: db, remote: remote, autoSync: false);
      addTearDown(repo.dispose);
      await db.upsertListsRows([
        ListsTableCompanion(
          id: const drift.Value(listId),
          groupId: const drift.Value('group-1'),
          name: const drift.Value('Groceries'),
          type: const drift.Value('todo'),
          createdAt: drift.Value(DateTime.utc(2026, 1, 1)),
          updatedAt: drift.Value(DateTime.utc(2026, 1, 1)),
        ),
      ]);
      await db.upsertListItemsRows(rows);
      ListDetailController? controller;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          grocerySeedProvider.overrideWith((ref) async {}),
          listServiceProviderAsync
              .overrideWith((ref) async => _UnusedListService()),
          listRepositoryProvider.overrideWith((ref) async => repo),
          authServiceProviderAsync.overrideWith((ref) async => _NoSavedUser()),
          bundledGrocerySuggestionServiceProvider
              .overrideWithValue(_NoBundledSuggestions()),
          canonicalLinkServiceProvider.overrideWithValue(links ?? _NoLinks()),
        ],
        child: MaterialApp(
          home: Consumer(builder: (context, ref, _) {
            controller ??= ListDetailController(ref: ref, listId: listId);
            return const SizedBox.shrink();
          }),
        ),
      ));
      addTearDown(() => controller?.dispose());
      await controller!.load();
      return controller!;
    }

    Future<Map<String, ListItem>> rows() async => {
          for (final item in await repo.getItemsByListOnce(listId))
            item.id: item,
        };

    Future<List<String>> queued() async =>
        [for (final op in await db.getOutboxBatch()) op.type];

    testWidgets('a field edit undoes and redoes, canonical link included',
        (tester) async {
      final c = await open(tester, [
        row('a', name: 'Milk', canonicalItemId: 'milk', quantity: 1),
      ]);
      final milk = (await rows())['a']!;

      await c.updateItemFields(milk, name: 'Oat milk', quantity: 2);
      expect(c.undoStack.canUndo, isTrue);
      expect((await rows())['a']!.canonicalItemId, isNull,
          reason: 'a rename drops the link');

      expect((await c.undo()).outcome, ListUndoOutcome.applied);
      var a = (await rows())['a']!;
      expect(a.name, 'Milk');
      expect(a.quantity, 1);
      expect(a.canonicalItemId, 'milk', reason: 'undoing the rename relinks');
      expect(c.undoStack.canUndo, isFalse);
      expect(c.undoStack.canRedo, isTrue);

      expect((await c.redo()).outcome, ListUndoOutcome.applied);
      a = (await rows())['a']!;
      expect(a.name, 'Oat milk');
      expect(a.quantity, 2);
      expect(a.canonicalItemId, isNull);
      expect(c.undoStack.canUndo, isTrue);
    });

    testWidgets('a tick undoes and redoes', (tester) async {
      final c = await open(tester, [row('a')]);
      final a = (await rows())['a']!;

      await c.toggleItem(a, true, disableAnimations: true);
      expect((await rows())['a']!.checked, isTrue);

      await c.undo();
      expect((await rows())['a']!.checked, isFalse);
      await c.redo();
      expect((await rows())['a']!.checked, isTrue);
    });

    testWidgets('check all is one step', (tester) async {
      final c = await open(tester, [
        row('a'),
        row('b', position: 1, checked: true),
        row('c', position: 2),
      ]);

      await c.completeAll();
      expect(c.undoStack.undoDepth, 1);
      await c.undo();
      final after = await rows();
      expect(after['a']!.checked, isFalse);
      expect(after['b']!.checked, isTrue,
          reason: 'only the rows check all ticked are unticked');
      expect(after['c']!.checked, isFalse);

      await c.redo();
      expect((await rows()).values.every((i) => i.checked), isTrue);
    });

    testWidgets(
        'an item that syncs while it is still being recognised is on the '
        'list once', (tester) async {
      final links = _SlowLinks();
      final c = await open(tester, [row('a')], links: links);
      final add = c.addItem('Bread');
      await tester.pump();
      await links.asked.future;
      // Sharing the list sends what is queued, whatever still waits.
      await repo.drainOutboxOnce();
      await tester.pump();
      links.answer.complete('bread');
      await add;

      final bread = c.items.where((i) => i.name == 'Bread').toList();
      expect(bread, hasLength(1));
      expect((await rows()).keys, contains(bread.single.id));
      expect((await rows())[bread.single.id]!.canonicalItemId, 'bread');
      await c.undo();
      expect((await rows()).values.map((i) => i.name), ['Item a']);
    });

    // A browser that has just joined unpacks the catalog into the same
    // database for many seconds.
    testWidgets('a line can be undone while the device is still storing it',
        (tester) async {
      final c = await open(tester, [row('a')]);
      final busy = Completer<void>();
      final unpacking = db.transaction(() => busy.future);

      final add = c.addItem('Bread');
      await tester.pump();
      expect(c.items.map((i) => i.name), ['Item a', 'Bread']);
      expect(c.undoStack.canUndo, isTrue);

      final undo = c.undo();
      await tester.pump();
      expect(c.items.map((i) => i.name), ['Item a']);
      // Added while the undo waits: not what it takes back.
      final eggs = c.addItem('Eggs');
      await tester.pump();
      final shown = <List<String>>[];
      c.addListener(() => shown.add([for (final i in c.items) i.name]));

      busy.complete();
      await unpacking;
      await add;
      await eggs;
      expect((await undo).outcome, ListUndoOutcome.applied);
      await tester.pump();
      expect(shown.any((names) => names.contains('Bread')), isFalse);
      expect((await rows()).values.map((i) => i.name), ['Item a', 'Eggs']);
      expect(c.items.map((i) => i.name), ['Item a', 'Eggs']);
      expect(await queued(), ['createItem']);

      await c.undo();
      expect((await rows()).values.map((i) => i.name), ['Item a']);
    });

    testWidgets('a line can be undone while it is still being recognised',
        (tester) async {
      final links = _SlowLinks();
      final c = await open(tester, [row('a')], links: links);
      final add = c.addItem('Bread');
      await tester.pump();
      await links.asked.future;
      await tester.pump();
      expect(c.undoStack.canUndo, isTrue);
      await c.undo();
      links.answer.complete('bread');
      await add;
      await tester.pump();
      expect((await rows()).keys, ['a']);
      expect(c.items.map((i) => i.name), ['Item a']);
    });

    testWidgets('a topped-up line that is still being stored goes back too',
        (tester) async {
      final c = await open(tester, [row('a', name: 'Milk')]);
      final busy = Completer<void>();
      final unpacking = db.transaction(() => busy.future);
      final add = c.addItem('2 Milk');
      await tester.pump();
      final undo = c.undo();
      busy.complete();
      await unpacking;
      await add;
      await undo;
      expect((await rows())['a']!.quantity, 1);
      await c.redo();
      expect((await rows())['a']!.quantity, 3);
    });

    testWidgets('an add undoes and redoes under the same id', (tester) async {
      final c = await open(tester, [row('a')]);

      await c.addItem('Eggs');
      final added = (await rows()).values.singleWhere((i) => i.name == 'Eggs');

      await c.undo();
      expect((await rows()).containsKey(added.id), isFalse);
      await c.redo();
      final back = (await rows())[added.id];
      expect(back, isNotNull);
      expect(back!.position, added.position);
      expect(await queued(), ['createItem'],
          reason: 'the queued create and delete cancel out');
    });

    testWidgets(
        'undoing an add after its temp id was adopted deletes the '
        'server row', (tester) async {
      final c = await open(tester, [row('a')]);

      await c.addItem('Eggs');
      await repo.drainOutboxOnce();
      await tester.pump();
      final serverId = '${remote.serverItemIdPrefix}1';
      expect((await rows()).containsKey(serverId), isTrue);

      expect((await c.undo()).outcome, ListUndoOutcome.applied);
      expect((await rows()).containsKey(serverId), isFalse);
      await repo.drainOutboxOnce();
      expect(remote.deleteItemCalls, [serverId]);

      await c.redo();
      expect((await rows()).containsKey(serverId), isTrue);
      expect(await queued(), ['restoreItem']);
    });

    Future<Map<String, String?>> learned() async => {
          for (final row in await db.select(db.itemAliasesTable).get())
            if (row.deletedAt == null) row.aliasText: row.canonicalItemId,
        };

    Future<void> know(String id, String name) => db.upsertCanonicalItems([
          CanonicalItemsTableCompanion.insert(
            id: id,
            groupId: 'group-1',
            nameEn: drift.Value(name),
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
          ),
        ]);

    testWidgets(
        'a suggestion picked for other words teaches them, unless undone',
        (tester) async {
      final c = await open(tester, []);
      await know('oat_milk', 'Oat milk');

      await c.addItem('Oat milk',
          canonicalItemId: 'oat_milk', pickedFromQuery: 'oatly');
      await c.undo();
      expect(await learned(), isEmpty, reason: 'a slip teaches nothing');
      expect(await queued(), isNot(contains('groceryLesson')));

      await c.redo();
      expect(await learned(), {'oatly': 'oat_milk'});
      expect(await queued(), contains('groceryLesson'));
    });

    testWidgets('a line respelled teaches the old spelling, unless undone',
        (tester) async {
      final c = await open(tester, [row('a', name: 'Mlk')],
          links: _Links({'Milk': 'milk'}));
      await know('milk', 'Milk');
      await c.updateItemFields((await rows())['a']!, name: 'Milk');
      await c.undo();
      expect(await learned(), isEmpty);
      await c.redo();
      expect(await learned(), {'mlk': 'milk'});
    });

    testWidgets('a line swapped for another thing teaches nothing',
        (tester) async {
      final c = await open(tester, [row('a', name: 'Butter')],
          links: _Links({'Margarine': 'margarine'}));
      await know('margarine', 'Margarine');
      await c.updateItemFields((await rows())['a']!, name: 'Margarine');
      await c.undo();
      await c.redo();
      expect(await learned(), isEmpty);
    });

    testWidgets('a merged add takes the quantity back', (tester) async {
      final c = await open(tester, [row('a', name: 'Milk')]);

      await c.addItem('2 Milk');
      var milk = (await rows())['a']!;
      expect(milk.quantity, 3);
      expect(milk.checked, isFalse);

      await c.undo();
      milk = (await rows())['a']!;
      expect(milk.quantity, 1);
      expect(milk.checked, isFalse);
      await c.redo();
      milk = (await rows())['a']!;
      expect(milk.quantity, 3);
      expect(milk.checked, isFalse);
    });

    testWidgets('an amount typed for a bought item is a new open line',
        (tester) async {
      final c = await open(tester, [row('a', name: 'Milk', checked: true)]);

      await c.addItem('2 Milk');

      final all = await rows();
      expect(all['a']!.checked, isTrue);
      expect(all['a']!.quantity, 1);
      final added = all.values.singleWhere((r) => r.id != 'a');
      expect(added.name, 'Milk');
      expect(added.quantity, 2);
      expect(added.checked, isFalse);
    });

    // "2 KG rice" topped up "Rice 1 kg" in the repository, which matches
    // units in any letters, but the controller took it for a new line, and
    // undo deleted Rice.
    testWidgets(
        'undoing a top-up with the unit in other letters keeps the line',
        (tester) async {
      final c = await open(tester, [row('a', name: 'Rice', unit: 'kg')]);

      final outcome = await c.addItem('2 KG rice');
      expect((await rows())['a']!.quantity, 3);

      await c.undo();
      final all = await rows();
      expect(all.keys, ['a']);
      expect(all['a']!.quantity, 1);
      expect(outcome, AddItemOutcome.increased);
    });

    // "2 rice" with a ticked "Rice 2 kg": the repository adds a new line (an
    // amount without a unit is not kilos of it), but the toast said Rice was
    // restored.
    testWidgets('an amount without the ticked line\'s unit is a new line',
        (tester) async {
      final c = await open(tester, [
        row('a', name: 'Rice', unit: 'kg', quantity: 2, checked: true),
      ]);

      expect(await c.addItem('2 rice'), AddItemOutcome.created);
      final all = await rows();
      expect(all, hasLength(2));
      expect(all['a']!.checked, isTrue);
      expect(all['a']!.quantity, 2);
    });

    testWidgets('re-adding a ticked item undoes to ticked, in place',
        (tester) async {
      final c = await open(tester, [
        row('a', name: 'Milk', checked: true, position: 0),
        row('b', position: 1),
      ]);

      expect(await c.addItem('milk'), AddItemOutcome.restored);
      expect((await rows())['a']!.position, 2);

      await c.undo();
      final milk = (await rows())['a']!;
      expect(milk.checked, isTrue);
      expect(milk.position, 0);
    });

    testWidgets(
        'undoing a delete while it is queued puts the row back as it '
        'was', (tester) async {
      final c = await open(tester, [
        row('a'),
        row('b', position: 1, checked: true, canonicalItemId: 'milk'),
        row('c', position: 2),
      ]);
      final b = (await rows())['b']!;

      await c.deleteItem(b);
      expect((await rows()).containsKey('b'), isFalse);

      final result = await c.undo();
      expect(result.outcome, ListUndoOutcome.applied);
      expect(result.restoredCount, 1);
      final back = (await rows())['b']!;
      expect(back.position, 1);
      expect(back.checked, isTrue);
      expect(back.canonicalItemId, 'milk');
      expect(await queued(), isEmpty);

      await c.redo();
      expect((await rows()).containsKey('b'), isFalse);
    });

    testWidgets('undoing a delete after it synced restores it on the server',
        (tester) async {
      final c = await open(tester, [row('a'), row('b', position: 1)]);

      await c.deleteItem((await rows())['b']!);
      await repo.drainOutboxOnce();
      expect(remote.deleteItemCalls, ['b']);

      await c.undo();
      expect((await rows())['b']!.position, 1);
      await repo.drainOutboxOnce();
      expect(remote.restoreItemCalls, ['b']);
      expect(remote.createItemCalls, isEmpty);
    });

    testWidgets('undoing clear checked restores every cleared row',
        (tester) async {
      final c = await open(tester, [
        row('a'),
        row('b', position: 1, checked: true),
        row('c', position: 2, checked: true),
      ]);

      await c.clearItems(onlyChecked: true);
      expect((await rows()).keys, ['a']);

      final result = await c.undo();
      expect(result.restoredCount, 2);
      expect((await rows()).keys.toSet(), {'a', 'b', 'c'});
      expect(await queued(), isEmpty, reason: 'the queued clear is withdrawn');

      await c.redo();
      expect((await rows()).keys, ['a']);
      await c.undo();
      expect((await rows()).keys.toSet(), {'a', 'b', 'c'});
    });

    testWidgets('a reorder undoes and redoes', (tester) async {
      final c = await open(tester, [
        row('a', position: 0),
        row('b', position: 1),
        row('c', position: 2),
      ]);
      await tester.pump();

      await c.reorderOpen(0, 2); // a to the end
      List<String> order(Map<String, ListItem> byId) => (byId.values.toList()
            ..sort((x, y) => x.position.compareTo(y.position)))
          .map((i) => i.id)
          .toList();
      expect(order(await rows()), ['b', 'c', 'a']);

      await c.undo();
      expect(order(await rows()), ['a', 'b', 'c']);
      await c.redo();
      expect(order(await rows()), ['b', 'c', 'a']);
    });

    testWidgets('a rename and a reminder undo and redo', (tester) async {
      final c = await open(tester, []);
      final at = DateTime.now().add(const Duration(days: 1));

      await c.renameList('Weekend');
      await c.setReminder(at);

      await c.undo();
      expect(c.remindAt, isNull);
      expect((await repo.queuedListReminder(listId))!.remindAt, isNull);
      await c.undo();
      expect(c.listName, 'Groceries');
      expect((await repo.getListOnce(listId))!.name, 'Groceries');

      await c.redo();
      expect(c.listName, 'Weekend');
      await c.redo();
      expect(c.remindAt!.isAtSameMomentAs(at), isTrue);
    });

    testWidgets('a step a housemate changed meanwhile is skipped',
        (tester) async {
      final c = await open(tester, [row('a', name: 'Milk')]);

      await c.updateItemFields((await rows())['a']!, name: 'Oat milk');
      // A household member renames it again over SSE.
      await db.upsertListItemsRows([row('a', name: 'Soy milk')]);

      final result = await c.undo();
      expect(result.outcome, ListUndoOutcome.changedElsewhere);
      expect((await rows())['a']!.name, 'Soy milk');
      expect(c.undoStack.canUndo, isFalse);
      expect(c.undoStack.canRedo, isFalse, reason: 'the step is dropped');
    });

    testWidgets('a removed item cannot be un-ticked', (tester) async {
      final c = await open(tester, [row('a')]);
      await c.toggleItem((await rows())['a']!, true, disableAnimations: true);
      await db.deleteListItemsByIds(['a']); // a housemate deleted it

      expect((await c.undo()).outcome, ListUndoOutcome.changedElsewhere);
    });

    Future<void> canonical(String id, String name) => db.upsertCanonicalItems([
          CanonicalItemsTableCompanion.insert(
            id: id,
            groupId: 'group-1',
            nameEn: drift.Value(name),
            createdAt: DateTime.utc(2026, 1, 1),
            updatedAt: DateTime.utc(2026, 1, 1),
          ),
        ]);

    Future<int> count(String table) async =>
        (await db.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle())
            .read<int>('n');

    testWidgets(
        'undoing a tick takes back its purchase exactly: history, '
        'bought-together counts and its queued ops', (tester) async {
      final c = await open(tester, [
        row('a', name: 'Milk', canonicalItemId: 'milk'),
        row('b', name: 'Bread', canonicalItemId: 'bread', position: 1),
      ]);
      await canonical('milk', 'Milk');
      await canonical('bread', 'Bread');

      await c.toggleItem((await rows())['b']!, true, disableAnimations: true);
      final afterBread = await queued();
      await c.toggleItem((await rows())['a']!, true, disableAnimations: true);
      expect(await count('purchase_history_table'), 2);
      expect(await count('item_cooccurrence_table'), 1,
          reason: 'milk was bought with the bread');

      await c.undo();
      expect((await rows())['a']!.checked, isFalse);
      expect(await count('purchase_history_table'), 1);
      expect(await count('item_cooccurrence_table'), 0);
      expect(await queued(), afterBread,
          reason: "the milk tick's update and purchase never leave the device");

      // Nothing of it reaches the server.
      await repo.drainOutboxOnce();
      expect(remote.groceryPurchaseCalls, hasLength(1));
      expect(remote.updateItemCalls.map((call) => call.itemId), ['b']);

      // Redo records it again, as a new tick would.
      await c.redo();
      expect(await count('purchase_history_table'), 2);
      expect(await count('item_cooccurrence_table'), 1);
    });

    testWidgets(
        'undoing a tick of an unrecognised word puts its tally back, '
        'and takes back a promotion it crossed', (tester) async {
      final c = await open(tester, [row('a', name: 'Fassi')]);

      await c.toggleItem((await rows())['a']!, true, disableAnimations: true);
      expect(await count('local_item_signals_table'), 1);
      await c.undo();
      expect(await count('local_item_signals_table'), 0);
      expect(await queued(), isEmpty);

      // Two earlier shopping trips already counted it: this tick promotes it.
      final seen = DateTime.now().subtract(const Duration(days: 2));
      await db.upsertLocalItemSignal(LocalItemSignalsTableData(
        groupId: 'group-1',
        normalizedName: 'fassi',
        displayName: 'Fassi',
        count: 2,
        firstSeen: seen.subtract(const Duration(days: 7)),
        lastSeen: seen,
      ).toCompanion(false));
      final before = await db.getLocalItemSignal(
          groupId: 'group-1', normalizedName: 'fassi');
      await c.toggleItem((await rows())['a']!, true, disableAnimations: true);
      final minted = (await rows())['a']!.canonicalItemId;
      expect(minted, isNotNull, reason: 'promoted on the third purchase');
      expect(await count('purchase_history_table'), 1);

      await c.undo();
      final signal = await db.getLocalItemSignal(
          groupId: 'group-1', normalizedName: 'fassi');
      expect(signal, before, reason: 'the tally is exactly as it was');
      expect((await rows())['a']!.canonicalItemId, isNull);
      expect(await db.getCanonicalItemsByIds([minted!]), isEmpty);
      expect(await count('purchase_history_table'), 0);
      expect(await queued(), isEmpty);
    });

    // Unticking on the list kept the purchase the tick recorded: it stayed in
    // the history and went to the server. Only undo took it back.
    testWidgets('a tick taken back on the list is not a purchase',
        (tester) async {
      final c = await open(tester, [
        row('a', name: 'Milk', canonicalItemId: 'milk'),
      ]);
      await canonical('milk', 'Milk');

      await c.toggleItem((await rows())['a']!, true, disableAnimations: true);
      expect(await count('purchase_history_table'), 1);
      await c.toggleItem((await rows())['a']!, false, disableAnimations: true);
      expect((await rows())['a']!.checked, isFalse);
      expect(await count('purchase_history_table'), 0);
      expect(await queued(), isNot(contains('recordPurchase')));

      // Undoing the untick says it was bought after all; redo takes it back.
      await c.undo();
      expect((await rows())['a']!.checked, isTrue);
      expect(await count('purchase_history_table'), 1);
      expect(await queued(), contains('recordPurchase'));
      await c.redo();
      expect((await rows())['a']!.checked, isFalse);
      expect(await count('purchase_history_table'), 0);
      expect(await queued(), isNot(contains('recordPurchase')));

      await repo.drainOutboxOnce();
      expect(remote.groceryPurchaseCalls, isEmpty);
    });

    // Tick, untick, tick, then undo twice: the item is ticked again and was
    // bought once. The second tick forgot that the untick had taken a
    // purchase back, so undoing the untick withdrew the one it recorded.
    testWidgets('undoing a re-tick and the untick before it keeps one purchase',
        (tester) async {
      final c = await open(tester, [
        row('a', name: 'Milk', canonicalItemId: 'milk'),
      ]);
      await canonical('milk', 'Milk');

      for (final value in [true, false, true]) {
        await c.toggleItem((await rows())['a']!, value,
            disableAnimations: true);
      }
      await c.undo();
      await c.undo();

      expect((await rows())['a']!.checked, isTrue);
      expect(await count('purchase_history_table'), 1);
      expect((await queued()).where((type) => type == 'recordPurchase'),
          hasLength(1));
    });

    testWidgets('an add that is undone never reaches the server',
        (tester) async {
      final c = await open(tester, [row('a')]);

      await c.addItem('Eggs');
      expect(await queued(), ['createItem']);
      await c.undo();
      expect(await queued(), isEmpty);

      await repo.drainOutboxOnce();
      expect(remote.createItemCalls, isEmpty);
      expect(remote.deleteItemCalls, isEmpty);
    });

    testWidgets(
        'a delete that is undone never reaches the server and keeps its '
        'id and place', (tester) async {
      final c = await open(tester, [
        row('a'),
        row('b', position: 1),
        row('c', position: 2),
      ]);

      await c.deleteItem((await rows())['b']!);
      await c.undo();
      final back = (await rows())['b']!;
      expect(back.position, 1);

      await repo.drainOutboxOnce();
      expect(remote.deleteItemCalls, isEmpty);
      expect(remote.restoreItemCalls, isEmpty);
      expect(remote.createItemCalls, isEmpty,
          reason: 'same id, so its photos still hang off it');
    });

    testWidgets(
        'notes are stored on the device and round-trip through '
        'an edit and its undo', (tester) async {
      final c = await open(tester, [row('a', name: 'Milk')]);
      await (db.update(db.listItemsTable)..where((t) => t.id.equals('a')))
          .write(const ListItemsTableCompanion(note: drift.Value('organic')));
      expect((await rows())['a']!.note, 'organic');

      // A name edit leaves the note alone, and so does its undo.
      await c.updateItemFields((await rows())['a']!, name: 'Oat milk');
      expect((await rows())['a']!.note, 'organic');
      await c.undo();
      expect((await rows())['a']!.name, 'Milk');
      expect((await rows())['a']!.note, 'organic');

      // A note edit is stored, and undone back to the note it replaced.
      await c.updateItemFields((await rows())['a']!, note: 'semi-skimmed');
      expect((await rows())['a']!.note, 'semi-skimmed');
      await c.undo();
      expect((await rows())['a']!.note, 'organic');
      await c.redo();
      expect((await rows())['a']!.note, 'semi-skimmed');

      // A new item's note is stored with it, and the server's note lands in
      // the cache on a refresh.
      final added = await repo.createItemOfflineFirst(listId,
          const CreateListItemRequest(name: 'Eggs', note: 'free range'));
      expect((await rows())[added.id]!.note, 'free range');
      remote.itemsToReturn = [
        ListItem(
          id: 'a',
          listId: listId,
          name: 'Milk',
          quantity: 1,
          unit: '',
          note: 'from the farm',
          checked: false,
          position: 0,
          createdAt: DateTime.utc(2026, 1, 5),
          updatedAt: DateTime.utc(2026, 1, 6),
        ),
      ];
      await (db.delete(db.outboxOps)).go();
      await repo.refreshItems(listId);
      expect((await rows())['a']!.note, 'from the farm');
    });

    testWidgets('a new change clears redo', (tester) async {
      final c = await open(tester, [row('a'), row('b', position: 1)]);

      await c.toggleItem((await rows())['a']!, true, disableAnimations: true);
      await c.undo();
      expect(c.undoStack.canRedo, isTrue);

      await c.toggleItem((await rows())['b']!, true, disableAnimations: true);
      expect(c.undoStack.canRedo, isFalse);
      expect((await c.redo()).outcome, ListUndoOutcome.nothing);
    });
  });

  testWidgets('adding items and syncing them fetches no photos',
      (tester) async {
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    await db.upsertListsRows([
      ListsTableCompanion(
        id: const drift.Value('list-1'),
        groupId: const drift.Value('group-1'),
        name: const drift.Value('Groceries'),
        type: const drift.Value('shopping'),
        createdAt: drift.Value(DateTime.utc(2026)),
        updatedAt: drift.Value(DateTime.utc(2026)),
      ),
    ]);
    final seeded = [_item('a', 0), _item('b', 1)];
    await db.upsertListItemsRows([
      for (final item in seeded)
        ListItemsTableCompanion(
          id: drift.Value(item.id),
          listId: drift.Value(item.listId),
          name: drift.Value(item.name),
          quantity: drift.Value(item.quantity),
          unit: drift.Value(item.unit),
          checked: drift.Value(item.checked),
          position: drift.Value(item.position),
          createdAt: drift.Value(item.createdAt),
          updatedAt: drift.Value(item.updatedAt),
        ),
    ]);
    final service = _PhotoCountingService()..itemsToReturn = seeded;
    final repo = ListRepository(db: db, remote: service, autoSync: false);
    ListDetailController? controller;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        grocerySeedProvider.overrideWith((ref) async {}),
        listServiceProviderAsync.overrideWith((ref) async => service),
        listRepositoryProvider.overrideWith((ref) async => repo),
        sseServiceProvider.overrideWithValue(_SilentSse()),
        authServiceProviderAsync.overrideWith((ref) => throw StateError('')),
        groupServiceProviderAsync.overrideWith((ref) => throw StateError('')),
        canonicalLinkServiceProvider.overrideWithValue(_NoLinks()),
        bundledGrocerySuggestionServiceProvider
            .overrideWithValue(_NoBundledSuggestions()),
      ],
      child: MaterialApp(
        home: Consumer(builder: (context, ref, _) {
          controller ??= ListDetailController(ref: ref, listId: 'list-1');
          return const SizedBox.shrink();
        }),
      ),
    ));
    // Drift and the drain run on real timers, as on a phone.
    await tester.runAsync(() async {
      await controller!.load();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final onOpen = service.photoFetches;

      for (var i = 0; i < 5; i++) {
        await controller!.addItem('thing $i');
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(controller!.items, hasLength(7));
      expect(service.photoFetches, onOpen,
          reason: 'the server has no photos for items it does not have');

      await repo.drainOutboxOnce();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(controller!.items.where((i) => i.id.startsWith('server-item-')),
          hasLength(5));
      expect(service.photoFetches, onOpen,
          reason: 'nor for items it has just created');
    });

    controller!.dispose();
    controller = null;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  group('removing a photo with the server one second away', () {
    Future<
        ({
          ListDetailController controller,
          _PhotoServer server,
          Future<void> Function() close,
        })> open(WidgetTester tester) async {
      final db = AppDatabase(drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ));
      addTearDown(db.close);
      await db.upsertListsRows([
        ListsTableCompanion(
          id: const drift.Value('list-1'),
          groupId: const drift.Value('group-1'),
          name: const drift.Value('Groceries'),
          type: const drift.Value('shopping'),
          createdAt: drift.Value(DateTime.utc(2026)),
          updatedAt: drift.Value(DateTime.utc(2026)),
        ),
      ]);
      final seeded = [_item('a', 0), _item('b', 1)];
      await db.upsertListItemsRows([
        for (final item in seeded)
          ListItemsTableCompanion(
            id: drift.Value(item.id),
            listId: drift.Value(item.listId),
            name: drift.Value(item.name),
            quantity: drift.Value(item.quantity),
            unit: drift.Value(item.unit),
            checked: drift.Value(item.checked),
            position: drift.Value(item.position),
            createdAt: drift.Value(item.createdAt),
            updatedAt: drift.Value(item.updatedAt),
          ),
      ]);
      final server = _PhotoServer()..itemsToReturn = seeded;
      final repo = ListRepository(db: db, remote: server, autoSync: false);
      ListDetailController? controller;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          grocerySeedProvider.overrideWith((ref) async {}),
          listServiceProviderAsync.overrideWith((ref) async => server),
          listRepositoryProvider.overrideWith((ref) async => repo),
          attachmentServiceProviderAsync
              .overrideWith((ref) async => server.attachments),
          sseServiceProvider.overrideWithValue(_SilentSse()),
          authServiceProviderAsync.overrideWith((ref) => throw StateError('')),
          groupServiceProviderAsync.overrideWith((ref) => throw StateError('')),
          canonicalLinkServiceProvider.overrideWithValue(_NoLinks()),
          bundledGrocerySuggestionServiceProvider
              .overrideWithValue(_NoBundledSuggestions()),
        ],
        child: MaterialApp(
          home: Consumer(builder: (context, ref, _) {
            controller ??= ListDetailController(ref: ref, listId: 'list-1');
            return const SizedBox.shrink();
          }),
        ),
      ));
      await tester.runAsync(() async {
        await controller!.load();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      expect(controller!.photosFor('a'), hasLength(1));
      server.latency = const Duration(seconds: 1);
      return (
        controller: controller!,
        server: server,
        close: () async {
          controller!.dispose();
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 1));
        },
      );
    }

    testWidgets('the photo leaves the line at once', (tester) async {
      final (:controller, :server, :close) = await open(tester);
      await tester.runAsync(() async {
        final clock = Stopwatch()..start();
        final removal = controller
            .removeItemPhoto(controller.items.firstWhere((i) => i.id == 'a'));
        while ((controller.photosFor('a') ?? const []).isNotEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
        final goneMs = clock.elapsedMilliseconds;
        await removal;
        await Future<void>.delayed(const Duration(milliseconds: 1100));
        // ignore: avoid_print
        print('F1 photo remove: gone $goneMs ms, '
            '${server.requestsAfterOpen} requests');
        // Well under the server's 1 s: the line did not wait for it. A tight
        // bound here only measured how loaded the test machine was.
        expect(goneMs, lessThan(500));
        expect(server.detached, ['att-1']);
        expect(server.attachments.deleted, ['att-1']);
      });
      await close();
    });

    testWidgets('a photo the server keeps comes back', (tester) async {
      final (:controller, :server, :close) = await open(tester);
      server.failDetach = true;
      await tester.runAsync(() async {
        await expectLater(
          controller
              .removeItemPhoto(controller.items.firstWhere((i) => i.id == 'a')),
          throwsA(isA<DioException>()),
        );
      });
      expect(controller.photosFor('a')?.single.attachmentId, 'att-1');
      expect(server.attachments.deleted, isEmpty);
      await close();
    });

    final bytes = Uint8List.fromList([1, 2, 3]);
    late AttachmentImageCache previousCache;
    setUp(() {
      previousCache = AttachmentImageCache.instance;
      AttachmentImageCache.instance = AttachmentImageCache(
        fetch: (url) async => throw StateError('no download: $url'),
        disk: _MemoryDisk(),
      );
    });
    tearDown(() => AttachmentImageCache.instance = previousCache);

    Future<void> settle(bool Function() done) async {
      while (!done()) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    }

    testWidgets(
        'a new photo shows at once and stays once sent, though the '
        "server's photo list has not caught up", (tester) async {
      final (:controller, :server, :close) = await open(tester);
      final b = controller.items.firstWhere((i) => i.id == 'b');
      await tester.runAsync(() async {
        final clock = Stopwatch()..start();
        await controller.addItemPhotoBytes(b, bytes,
            filename: 'b.jpg', contentType: 'image/jpeg');
        final shownMs = clock.elapsedMilliseconds;
        expect(controller.photoBytesFor('b'), bytes);
        expect(controller.pendingPhotoFor('b')?.failed, isFalse);

        await settle(() => controller.pendingPhotoFor('b') == null);
        final sentMs = clock.elapsedMilliseconds;
        await Future<void>.delayed(const Duration(milliseconds: 1100));
        // ignore: avoid_print
        print('057 photo add: shown $shownMs ms, sent $sentMs ms, '
            '${server.requestsAfterOpen} requests');
        // Well under the server's 1 s (see above).
        expect(shownMs, lessThan(500));
        expect(server.attached, ['b:att-new']);
        // The server's list (stale here) does not take it off the line.
        expect(controller.photosFor('b')?.single.attachmentId, 'att-new');
        expect(controller.photoBytesFor('b'), bytes);
      });
      await close();
    });

    testWidgets('a photo that could not be sent stays on its line to retry',
        (tester) async {
      final (:controller, :server, :close) = await open(tester);
      final b = controller.items.firstWhere((i) => i.id == 'b');
      server.failAttach = true;
      await tester.runAsync(() async {
        await controller.addItemPhotoBytes(b, bytes,
            filename: 'b.jpg', contentType: 'image/jpeg');
        await settle(() => controller.pendingPhotoFor('b')?.failed ?? true);
        expect(controller.pendingPhotoFor('b')?.failed, isTrue);
        expect(controller.photoBytesFor('b'), bytes);
        expect(controller.photosFor('b'), isNull);

        server.failAttach = false;
        controller.retryPhoto(controller.pendingPhotoFor('b')!);
        await settle(() => controller.pendingPhotoFor('b') == null);
      });
      expect(server.attached, ['b:att-new']);
      // The retry attached what was already uploaded.
      expect(server.attachments.uploads, 1);
      expect(controller.photosFor('b')?.single.attachmentId, 'att-new');
      await close();
    });
  });
}

/// The server for photos: item a has one, and every request takes [latency].
class _PhotoServer extends _PhotoCountingService {
  Duration latency = Duration.zero;
  bool failDetach = false;
  bool failAttach = false;
  final attached = <String>[];

  @override
  Future<void> attachItemPhoto({
    required String groupId,
    required String itemId,
    required String attachmentId,
  }) async {
    await roundTrip();
    if (failAttach) {
      throw DioException(
        requestOptions: RequestOptions(path: '/photos'),
        response: Response(
            requestOptions: RequestOptions(path: '/photos'), statusCode: 503),
        type: DioExceptionType.badResponse,
      );
    }
    attached.add('$itemId:$attachmentId');
  }

  int requestsAfterOpen = 0;
  final detached = <String>[];
  late final attachments = _SlowAttachments(this);

  Future<void> roundTrip() async {
    if (latency == Duration.zero) return;
    requestsAfterOpen++;
    await Future<void>.delayed(latency);
  }

  @override
  Future<Map<String, List<ListItemPhoto>>> listAllItemPhotos({
    required String groupId,
    required String listId,
  }) async {
    await roundTrip();
    return {
      'a': [
        ListItemPhoto(
          attachmentId: 'att-1',
          contentType: 'image/jpeg',
          byteSize: 10,
          createdAt: DateTime.utc(2026),
          url: 'https://files.test/att-1',
        ),
      ],
    };
  }

  @override
  Future<List<ListItemPhoto>> listItemPhotos({
    required String groupId,
    required String itemId,
  }) async {
    await roundTrip();
    return [];
  }

  @override
  Future<void> detachItemPhoto({
    required String groupId,
    required String itemId,
    required String attachmentId,
  }) async {
    await roundTrip();
    if (failDetach) {
      throw DioException(
        requestOptions: RequestOptions(path: '/photos'),
        type: DioExceptionType.badResponse,
      );
    }
    detached.add(attachmentId);
  }
}

class _MemoryDisk implements AttachmentImageDisk {
  final files = <String, Uint8List>{};

  @override
  Future<Uint8List?> read(String key) async => files[key];

  @override
  Future<void> write(String key, Uint8List bytes) async => files[key] = bytes;
}

class _SlowAttachments implements AttachmentService {
  _SlowAttachments(this.server);

  final _PhotoServer server;
  final deleted = <String>[];
  int uploads = 0;

  Attachment get _new => Attachment(
        id: 'att-new',
        groupId: 'group-1',
        userId: 'me',
        purpose: 'list_item_photo',
        objectKey: 'k',
        contentType: 'image/jpeg',
        byteSize: 3,
        status: 'ready',
        createdAt: DateTime.utc(2026),
      );

  @override
  Future<UploadIntent> createUploadIntent({
    required String groupId,
    required String purpose,
    required String filename,
    required String contentType,
    required int byteSize,
  }) async {
    await server.roundTrip();
    uploads++;
    return UploadIntent(
        attachment: _new,
        objectKey: 'k',
        uploadUrl: 'https://files.test/put',
        expiresIn: 60);
  }

  @override
  Future<void> uploadToPresignedUrl({
    required String uploadUrl,
    required Uint8List bytes,
    required String contentType,
  }) =>
      server.roundTrip();

  @override
  Future<Attachment> finalizeUpload({
    required String groupId,
    required String attachmentId,
  }) async {
    await server.roundTrip();
    return _new;
  }

  @override
  Future<void> deleteAttachment({
    required String groupId,
    required String attachmentId,
  }) async {
    await server.roundTrip();
    deleted.add(attachmentId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
