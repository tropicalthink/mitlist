import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/outbox_coordinator.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;

import '../support/fakes.dart';
import '../support/unanswered_server.dart';

/// Plan 072's data threads on the device: which receipt ticked a line
/// (thread 3), the lines a shopping trip's expense pays for, and the
/// handoff a chore turn carries (thread 6).
const _expense = '33333333-3333-4333-8333-333333333333';
const _listId = 'list-1';

/// Stops once as a synced id is about to reach the list lines.
class _DiesOnce extends AppDatabase {
  _DiesOnce()
      : super(drift.DatabaseConnection(NativeDatabase.memory(),
            closeStreamsSynchronously: true));
  bool dies = false;

  @override
  Future<List<({String listId, String itemId, String field})>>
      adoptListItemLinkTarget({required String oldId, required String newId}) {
    if (dies) {
      dies = false;
      throw StateError('killed');
    }
    return super.adoptListItemLinkTarget(oldId: oldId, newId: newId);
  }
}

/// Lets something else write as a pass of the outbox begins.
class _Interrupted extends AppDatabase {
  _Interrupted()
      : super(drift.DatabaseConnection(NativeDatabase.memory(),
            closeStreamsSynchronously: true));
  Future<void> Function()? meanwhile;

  @override
  Future<List<OutboxOp>> getFailedOutboxOps({int maxAttempts = 10}) async {
    final then = meanwhile;
    meanwhile = null;
    await then?.call();
    return super.getFailedOutboxOps(maxAttempts: maxAttempts);
  }
}

class _ListService extends FakeListService {
  @override
  Future<ItemList> getList(String id) async => ItemList(
        id: id,
        groupId: 'g1',
        name: 'Groceries',
        type: 'shopping',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
}

void main() {
  late AppDatabase db;
  late FakeListService remote;
  late ListRepository repo;
  bool? receiptInk = true;

  setUp(() async {
    db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    remote = _ListService();
    receiptInk = true;
    repo = ListRepository(db: db, remote: remote, autoSync: false)
      ..receiptInkLookup = () async => receiptInk;
    await db.upsertListsRows([
      ListsTableCompanion(
        id: const drift.Value(_listId),
        groupId: const drift.Value('g1'),
        name: const drift.Value('Groceries'),
        type: const drift.Value('shopping'),
        createdAt: drift.Value(DateTime.utc(2026)),
        updatedAt: drift.Value(DateTime.utc(2026)),
      ),
    ]);
    // The receipt's expense, as the scan saved it before it ticks anything.
    await db.into(db.expensesTable).insert(ExpensesTableCompanion.insert(
          id: _expense,
          groupId: 'g1',
          payerId: 'me',
          amount: 300,
          description: 'Groceries',
          category: 'groceries',
          currency: 'EUR',
          notes: '',
          date: DateTime.utc(2026, 12, 20),
          createdAt: DateTime.utc(2026, 12, 20),
        ));
  });

  tearDown(() => db.close());

  Future<ListItemsTableData> row(String name) async =>
      (await db.getItemsByListOnce(_listId)).singleWhere((r) => r.name == name);

  // The fake server renames what it is sent; the id stays.
  Future<ListItemsTableData> byId(String id) async =>
      (await db.getItemsByListOnce(_listId)).singleWhere((r) => r.id == id);

  Future<String> onServer(String name) async {
    await repo.createItemOfflineFirst(
        _listId, CreateListItemRequest(name: name));
    await repo.drainOutboxOnce();
    remote.updateItemCalls.clear();
    return (await row(name)).id;
  }

  group('receipt ink', () {
    test('the tick names its receipt to a server that keeps it', () async {
      final id = await onServer('Milk');
      await repo.completeItemsOfflineFirst({
        _listId: [id]
      }, tickedByExpenseId: _expense);
      expect((await row('Milk')).tickedByExpenseId, _expense);

      await repo.drainOutboxOnce();
      final sent = remote.updateItemCalls.single.req;
      expect(sent.checked, isTrue);
      expect(sent.toJson()['ticked_by_expense_id'], _expense);
      // The fake answers without it: the line keeps its receipt.
      expect((await byId(id)).tickedByExpenseId, _expense);
    });

    test('an older server gets the tick alone; the device keeps the receipt',
        () async {
      receiptInk = false;
      final id = await onServer('Eggs');
      await repo.completeItemsOfflineFirst({
        _listId: [id]
      }, tickedByExpenseId: _expense);
      await repo.drainOutboxOnce();
      final sent = remote.updateItemCalls.single.req;
      expect(sent.checked, isTrue);
      expect(sent.toJson(), isNot(contains('ticked_by_expense_id')));
      expect((await byId(id)).tickedByExpenseId, _expense);
    });

    test(
        'a receipt saved offline: the tick goes, then the receipt follows '
        'once its expense syncs', () async {
      final id = await onServer('Butter');
      final finance = FakeFinanceService()..serverExpenseId = _expense;
      final money = FinanceRepository(db: db, remote: finance, autoSync: false);
      final local = await money.createExpenseOfflineFirst(CreateExpenseRequest(
        groupId: 'g1',
        payerId: 'me',
        amount: 450,
        baseAmount: 450,
        description: 'Corner shop',
        date: DateTime.utc(2026, 12, 20),
      ));
      await repo.completeItemsOfflineFirst({
        _listId: [id]
      }, tickedByExpenseId: local.id);

      await repo.drainOutboxOnce();
      expect(remote.updateItemCalls.single.req.toJson(),
          isNot(contains('ticked_by_expense_id')),
          reason: 'a local id means nothing to the server');
      expect((await byId(id)).tickedByExpenseId, local.id);

      remote.updateItemCalls.clear();
      await money.drainOutboxOnce();
      expect((await byId(id)).tickedByExpenseId, _expense);
      await repo.drainOutboxOnce();
      expect(remote.updateItemCalls.single.req.toJson(),
          {'ticked_by_expense_id': _expense});
    });

    test('a tick sent before the server could be asked gets its receipt after',
        () async {
      final id = await onServer('Milk');
      // Opened again, without an answer yet.
      receiptInk = null;
      repo = ListRepository(db: db, remote: remote, autoSync: false)
        ..receiptInkLookup = () async => receiptInk;
      await repo.completeItemsOfflineFirst({
        _listId: [id]
      }, tickedByExpenseId: _expense);
      await repo.drainOutboxOnce();
      expect(remote.updateItemCalls.single.req.toJson(),
          isNot(contains('ticked_by_expense_id')),
          reason: 'the tick never waits for it');

      receiptInk = true;
      await repo.drainOutboxOnce();
      expect(remote.updateItemCalls.last.req.toJson(),
          {'ticked_by_expense_id': _expense});
      await repo.drainOutboxOnce();
      expect(remote.updateItemCalls, hasLength(2));
    });

    test('a receipt saved in the moment the outbox begins to send', () async {
      await db.close();
      final slow = _Interrupted();
      db = slow;
      repo = ListRepository(db: db, remote: remote, autoSync: false)
        ..receiptInkLookup = () async => receiptInk;
      final id = await onServer('Butter');
      final finance = FakeFinanceService()..serverExpenseId = _expense;
      final money = FinanceRepository(db: db, remote: finance, autoSync: false);
      slow.meanwhile = () async {
        final local =
            await money.createExpenseOfflineFirst(CreateExpenseRequest(
          groupId: 'g1',
          payerId: 'me',
          amount: 450,
          baseAmount: 450,
          description: 'Corner shop',
          date: DateTime.utc(2026, 12, 20),
        ));
        await repo.completeItemsOfflineFirst({
          _listId: [id]
        }, tickedByExpenseId: local.id);
      };
      await repo.drainOutboxOnce();
      expect(remote.updateItemCalls.single.req.toJson(),
          isNot(contains('ticked_by_expense_id')),
          reason: 'the server does not know that expense yet');

      await money.drainOutboxOnce();
      await repo.drainOutboxOnce();
      expect(remote.updateItemCalls.last.req.toJson(),
          {'ticked_by_expense_id': _expense});
    });

    test('a line ticked after its expense synced names it as the server does',
        () async {
      final id = await onServer('Butter');
      db.noteSyncedId('44444444-4444-4444-8444-444444444444', _expense);
      await repo.completeItemsOfflineFirst({
        _listId: [id]
      }, tickedByExpenseId: '44444444-4444-4444-8444-444444444444');
      expect((await byId(id)).tickedByExpenseId, _expense);
      await repo.drainOutboxOnce();
      expect(remote.updateItemCalls.single.req.toJson()['ticked_by_expense_id'],
          _expense);
    });

    test('an app killed as the expense syncs still links the line later',
        () async {
      await db.close();
      final dying = _DiesOnce();
      db = dying;
      repo = ListRepository(db: db, remote: remote, autoSync: false)
        ..receiptInkLookup = () async => receiptInk;
      await repo.createItemOfflineFirst(
          _listId, const CreateListItemRequest(name: 'Oil'));
      await repo.drainOutboxOnce();
      final id = (await row('Oil')).id;
      final finance = FakeFinanceService()..serverExpenseId = _expense;
      final money = FinanceRepository(db: db, remote: finance, autoSync: false);
      final local = await money.createExpenseOfflineFirst(CreateExpenseRequest(
        groupId: 'g1',
        payerId: 'me',
        amount: 300,
        baseAmount: 300,
        description: 'Corner shop',
        date: DateTime.utc(2026, 12, 20),
      ));
      await repo.completeItemsOfflineFirst({
        _listId: [id]
      }, tickedByExpenseId: local.id);

      dying.dies = true;
      await money.drainOutboxOnce().catchError((Object _) {});
      // Opened again.
      await db.customUpdate(
          'UPDATE outbox_ops SET attempt_count = 0, last_attempt_at = NULL');
      await money.drainOutboxOnce();
      expect((await byId(id)).tickedByExpenseId, _expense);
    });

    test('an expense that syncs before the tick goes: the tick carries it',
        () async {
      final id = await onServer('Bread');
      final finance = FakeFinanceService()..serverExpenseId = _expense;
      final money = FinanceRepository(db: db, remote: finance, autoSync: false);
      final local = await money.createExpenseOfflineFirst(CreateExpenseRequest(
        groupId: 'g1',
        payerId: 'me',
        amount: 300,
        baseAmount: 300,
        description: 'Bakery',
        date: DateTime.utc(2026, 12, 20),
      ));
      await repo.completeItemsOfflineFirst({
        _listId: [id]
      }, tickedByExpenseId: local.id);
      await money.drainOutboxOnce();
      await repo.drainOutboxOnce();
      final sent = remote.updateItemCalls.single.req.toJson();
      expect(sent['checked'], isTrue);
      expect(sent['ticked_by_expense_id'], _expense);
    });

    // Scanned while the lines were still on their way: the sheet holds the
    // ids they had on the device.
    test('ticks a line that synced since the receipt was read', () async {
      await repo.createItemOfflineFirst(
          _listId, const CreateListItemRequest(name: 'Rice'));
      final read = (await row('Rice')).id;
      await repo.drainOutboxOnce();
      final now = (await row('Rice')).id;
      expect(now, isNot(read));

      await repo.completeItemsOfflineFirst({
        _listId: [read]
      }, tickedByExpenseId: _expense);
      expect((await byId(now)).checked, isTrue);
    });

    // The server refused the expense for good (its payer has just moved
    // out), and the person dropped it in the sync sheet.
    Future<(FinanceRepository, OutboxCoordinator, Expense)>
        refusedReceipt() async {
      final options = RequestOptions(path: '/expenses');
      final finance = FakeFinanceService()
        ..throwOnCreate = DioException(
            requestOptions: options,
            type: DioExceptionType.badResponse,
            response: Response<void>(requestOptions: options, statusCode: 400));
      final money = FinanceRepository(db: db, remote: finance, autoSync: false);
      final connectivity = FakeConnectivityService(initiallyOnline: false);
      addTearDown(connectivity.dispose);
      final sync = OutboxCoordinator(
        db: db,
        connectivity: connectivity,
        listRepo: repo,
        financeRepo: money,
        recipeRepo: RecipeRepository(db: db, remote: RecipeServer()),
        choreRepo: ChoreRepository(db: db, remote: FakeChoreService()),
        pinwallRepo: PinwallRepository(db: db, remote: PinwallServer()),
      );
      addTearDown(sync.dispose);
      final local = await money.createExpenseOfflineFirst(CreateExpenseRequest(
        groupId: 'g1',
        payerId: 'someone-who-left',
        amount: 300,
        baseAmount: 300,
        description: 'Bakery',
        date: DateTime.utc(2026, 12, 20),
      ));
      return (money, sync, local);
    }

    test(
        'a receipt the server refused and the person dropped comes off the '
        'line, which stays ticked', () async {
      final id = await onServer('Rolls');
      final (money, sync, local) = await refusedReceipt();
      await repo.completeItemsOfflineFirst({
        _listId: [id]
      }, tickedByExpenseId: local.id);
      await repo.drainOutboxOnce();
      await money.drainOutboxOnce();

      await sync.discardFailedOp((await db.getFailedOutboxOps()).single.id);

      final line = await byId(id);
      expect(line.checked, isTrue);
      expect(line.tickedByExpenseId, isNull,
          reason: 'it would open an expense that is nowhere');
    });

    test('and a tick still queued then goes out as a plain tick', () async {
      final id = await onServer('Buns');
      final (money, sync, local) = await refusedReceipt();
      await repo.completeItemsOfflineFirst({
        _listId: [id]
      }, tickedByExpenseId: local.id);
      await money.drainOutboxOnce();

      await sync.discardFailedOp((await db.getFailedOutboxOps()).single.id);

      expect((await byId(id)).checked, isTrue);
      await repo.drainOutboxOnce();
      final sent = remote.updateItemCalls.single.req.toJson();
      expect(sent['checked'], isTrue, reason: 'the tick is the person\'s own');
      expect(sent, isNot(contains('ticked_by_expense_id')));
      expect(await db.outboxCount(), 0);
    });

    test(
        'a receipt whose expense a housemate deleted comes off the line when '
        'the list is read again', () async {
      final id = await onServer('Bread');
      await repo.completeItemsOfflineFirst({
        _listId: [id]
      }, tickedByExpenseId: _expense);
      // Still on its way: a read in between leaves the receipt.
      remote.itemsToReturn = [
        ListItem(
            id: id,
            listId: _listId,
            name: 'Bread',
            quantity: 1,
            unit: '',
            checked: true,
            position: 0,
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2027))
      ];
      await repo.refreshItems(_listId);
      expect((await byId(id)).tickedByExpenseId, _expense);

      await repo.drainOutboxOnce();
      // The expense is deleted elsewhere: the server's line is ticked, by
      // no receipt.
      await repo.refreshItems(_listId);
      expect((await byId(id)).checked, isTrue);
      expect((await byId(id)).tickedByExpenseId, isNull);
    });

    test('a server that keeps no receipts never takes one off', () async {
      receiptInk = false;
      final id = await onServer('Rice');
      await repo.completeItemsOfflineFirst({
        _listId: [id]
      }, tickedByExpenseId: _expense);
      await repo.drainOutboxOnce();
      remote.itemsToReturn = [
        ListItem(
            id: id,
            listId: _listId,
            name: 'Rice',
            quantity: 1,
            unit: '',
            checked: true,
            position: 0,
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2027))
      ];
      await repo.refreshItems(_listId);
      expect((await byId(id)).tickedByExpenseId, _expense);
    });

    test('unticking takes the receipt off', () async {
      final id = await onServer('Jam');
      await repo.completeItemsOfflineFirst({
        _listId: [id]
      }, tickedByExpenseId: _expense);
      await repo.updateItemOfflineFirst(
          _listId, id, const UpdateListItemRequest(checked: false));
      expect((await row('Jam')).tickedByExpenseId, isNull);
    });

    test('a server copy carries it; an edit keeps it while ticked', () {
      final item = ListItem.fromJson({
        'id': 'i1',
        'list_id': _listId,
        'name': 'Milk',
        'checked': true,
        'created_at': '2026-12-20T10:00:00Z',
        'updated_at': '2026-12-20T10:00:00Z',
        'ticked_by_expense_id': _expense,
      });
      expect(item.tickedByExpenseId, _expense);
      expect(item.toJson()['ticked_by_expense_id'], _expense);
      final at = DateTime.utc(2026, 12, 21);
      expect(
          const UpdateListItemRequest(name: 'Oat milk')
              .applyTo(item, at: at)
              .tickedByExpenseId,
          _expense);
      expect(
          const UpdateListItemRequest(checked: false)
              .applyTo(item, at: at)
              .tickedByExpenseId,
          isNull);
    });
  });

  group('the trip expense', () {
    test('sends the lines the server knows, not those made on the device',
        () async {
      final finance = FakeFinanceService();
      final money = FinanceRepository(db: db, remote: finance, autoSync: false);
      const known = '44444444-4444-4444-8444-444444444444';
      await money.createExpenseOfflineFirst(CreateExpenseRequest(
        groupId: 'g1',
        payerId: 'me',
        amount: 1200,
        baseAmount: 1200,
        description: 'Groceries',
        date: DateTime.utc(2026, 12, 20),
        listItemIds: const [known, 'local-item-1'],
      ));
      await money.drainOutboxOnce();
      final sent = finance.createCalls.single;
      expect(sent.listItemIds, [known]);
      expect(sent.toJson()['list_item_ids'], [known]);
    });

    // The lines on both sides, as the server sends them: milk has a price.
    const milk = '44444444-4444-4444-8444-444444444444';
    const salt = '55555555-5555-4555-8555-555555555555';
    ListItem line(String id, {int? priceCents, String? coveredBy}) =>
        ListItem.fromJson({
          'id': id,
          'list_id': _listId,
          'name': id == milk ? 'Milk' : 'Salt',
          'price_cents': priceCents,
          'created_at': '2026-12-20T10:00:00Z',
          'updated_at': '2026-12-20T10:00:00Z',
          if (coveredBy != null) 'generated_expense_id': coveredBy,
        });

    test('the lines it paid for know at once, and are free once it is deleted',
        () async {
      await repo.applyServerItem(line(milk, priceCents: 250));
      await repo.applyServerItem(line(salt));
      final finance = FakeFinanceService()..serverExpenseId = _expense;
      final money = FinanceRepository(db: db, remote: finance, autoSync: false);
      await money.createExpenseOfflineFirst(CreateExpenseRequest(
        groupId: 'g1',
        payerId: 'me',
        amount: 250,
        baseAmount: 250,
        description: 'Groceries',
        date: DateTime.utc(2026, 12, 20),
        listItemIds: const [milk, salt],
      ));
      await money.drainOutboxOnce();
      expect((await byId(milk)).generatedExpenseId, _expense);
      expect((await byId(salt)).generatedExpenseId, isNull,
          reason: 'the server marks priced lines only');

      await money.deleteExpenseOfflineFirst(_expense);
      await money.drainOutboxOnce();
      expect((await byId(milk)).generatedExpenseId, isNull);
    });

    test('a refetch says which expense covers a line, and that none does',
        () async {
      remote.itemsToReturn = [line(milk, priceCents: 250, coveredBy: _expense)];
      await repo.refreshListDetail(_listId);
      expect((await byId(milk)).generatedExpenseId, _expense);

      // An edit on this phone leaves it.
      await repo.updateItemOfflineFirst(
          _listId, milk, const UpdateListItemRequest(checked: true));
      expect((await byId(milk)).generatedExpenseId, _expense);

      // Deleted on another phone: the server names none any more, also
      // while the tick is still on its way.
      remote.itemsToReturn = [line(milk, priceCents: 250)];
      await repo.refreshListDetail(_listId);
      expect((await byId(milk)).checked, isTrue);
      expect((await byId(milk)).generatedExpenseId, isNull);
    });

    test('a server copy carries the expense that covers the line', () {
      final item = line(milk, priceCents: 250, coveredBy: _expense);
      expect(item.toJson()['generated_expense_id'], _expense);
      expect(item.unpaidCents, 0);
      final free = line(milk, priceCents: 250);
      expect(free.toJson(), isNot(contains('generated_expense_id')));
      expect(free.unpaidCents, 250);
      expect(item, isNot(free));
    });

    test('an expense without trip lines sends no field', () {
      final req = CreateExpenseRequest(
        groupId: 'g1',
        payerId: 'me',
        amount: 1,
        baseAmount: 1,
        description: 'x',
        date: DateTime.utc(2026),
      );
      expect(req.toJson(), isNot(contains('list_item_ids')));
    });
  });

  group('away handoffs', () {
    test('a turn says who it came from and till when', () {
      final turn = ChoreAssignment.fromJson({
        'id': 'a1',
        'chore_id': 'c1',
        'user_id': 'me',
        'status': 'pending',
        'due_date': '2026-12-22T00:00:00Z',
        'assigned_at': '2026-12-20T00:00:00Z',
        'handed_from': 'sam',
        'handed_reason': 'away',
        'away_ends_on': '2026-12-24',
      });
      expect(turn.handedForAway, isTrue);
      expect(turn.awayEndsOn, DateTime(2026, 12, 24));
      expect(turn.handoffJson(), {
        'handed_from': 'sam',
        'handed_reason': 'away',
        'away_ends_on': '2026-12-24',
      });
      // A copy read back from the device says the same.
      final again = ChoreAssignment.fromJson({
        'id': 'a1',
        'chore_id': 'c1',
        'user_id': 'me',
        'status': 'pending',
        'due_date': '2026-12-22T00:00:00Z',
        'assigned_at': '2026-12-20T00:00:00Z',
        ...turn.handoffJson(),
      });
      expect(again.handedForAway, isTrue);
    });

    test('a turn passed on because someone left says nothing of time away', () {
      final turn = ChoreAssignment.fromJson({
        'id': 'a1',
        'chore_id': 'c1',
        'user_id': 'me',
        'status': 'pending',
        'due_date': '2026-12-22T00:00:00Z',
        'assigned_at': '2026-12-20T00:00:00Z',
        'handed_from': 'sam',
        'handed_reason': 'leaving',
      });
      expect(turn.handedForAway, isFalse);
    });

    test('ended time away counts the turns it passed on', () {
      final away = MemberAway.fromJson({
        'user_id': 'me',
        'starts_on': '2026-12-10',
        'ends_on': '2026-12-15',
        'handed': 3,
      });
      expect(away.handed, 3);
      expect(
          MemberAway.fromJson({
            'user_id': 'me',
            'starts_on': '2026-12-10',
            'ends_on': '2026-12-15',
          }).handed,
          0);
    });
  });
}
