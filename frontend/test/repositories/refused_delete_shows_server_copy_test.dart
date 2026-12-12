import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/finance_models.dart' as api;
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/services/outbox_coordinator.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;

import '../support/fakes.dart';
import '../support/unanswered_server.dart';

// A delete or archive the server refused (a 4xx: not allowed, say) changed
// nothing there: the thing still exists for everyone. The refused op waits in
// the sync sheet for Retry or Discard, and meanwhile the screen shows the
// thing as the server holds it, as it does for a refused edit.

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

const _groupId = 'group-1';

DioException _forbidden(String path) => DioException(
      requestOptions: RequestOptions(path: path),
      response:
          Response(requestOptions: RequestOptions(path: path), statusCode: 403),
      type: DioExceptionType.badResponse,
    );

class _Lists extends ListServer {
  bool refuseDeletes = true;
  final deletes = <String>[];

  @override
  Future<void> deleteList(String id, {String? idempotencyKey}) async {
    deletes.add(id);
    if (refuseDeletes) throw _forbidden('/lists/$id');
    return super.deleteList(id, idempotencyKey: idempotencyKey);
  }
}

class _Notes extends PinwallServer {
  @override
  Future<void> deletePost(String groupId, String postId,
          {String? idempotencyKey}) async =>
      throw _forbidden('/pinwall/$postId');
}

class _Chores extends FakeChoreService {
  bool refuseDeletes = true;

  @override
  Future<void> deleteChore(String id, {String? idempotencyKey}) async {
    if (refuseDeletes) throw _forbidden('/chores/$id');
    currentChores = [
      for (final c in currentChores!)
        if (c.chore.id != id) c,
    ];
  }
}

class _Money extends FakeFinanceService {
  final expenses = <api.Expense>[];

  @override
  Future<List<api.Expense>> listExpenses(String groupId,
          {int limit = 50, int offset = 0}) async =>
      offset == 0 ? expenses : const [];

  @override
  Future<api.FinanceSummary> getFinanceSummary(String groupId) async =>
      const api.FinanceSummary(balances: [], reimbursements: []);

  bool refuseDeletes = true;

  @override
  Future<void> deleteExpense(String id, {String? idempotencyKey}) async {
    if (refuseDeletes) throw _forbidden('/expenses/$id');
    expenses.removeWhere((e) => e.id == id);
  }
}

class _Settlements extends FakeFinanceService {
  bool refuseCancels = true;

  @override
  Future<void> cancelSettlement(String settlementId,
      {String? idempotencyKey}) async {
    if (refuseCancels) throw _forbidden('/finance/settlements/$settlementId');
    settlements!.removeWhere((s) => s.id == settlementId);
  }

  @override
  Future<api.FinanceSummary> getFinanceSummary(String groupId) async =>
      const api.FinanceSummary(balances: [], reimbursements: []);
}

/// Retry on the one failed op, as the sync sheet's Retry does, then the
/// drain that sends it.
Future<void> _retry(AppDatabase db, Future<void> Function() drain) async {
  await db.resetFailedOutboxOps();
  await drain();
}

class _Meals implements MealPlanService {
  @override
  Future<List<dynamic>> listMealPlansRaw(String groupId,
          {required String from, required String to}) async =>
      [
        {
          'id': 'server-meal-1',
          'group_id': groupId,
          'date': '2026-10-14',
          'slot': 'dinner',
          'recipe_id': 'server-recipe-1',
          'servings': 2,
          'created_at': '2026-10-01T00:00:00Z',
          'updated_at': '2026-10-01T00:00:00Z',
        },
      ];

  @override
  Future<void> deleteMealPlanRaw(String id, {String? idempotencyKey}) async =>
      throw _forbidden('/meal-plans/$id');

  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('unexpected: ${i.memberName}');
}

void main() {
  late AppDatabase db;

  setUp(() => db = _memoryDb());
  tearDown(() => db.close());

  group('a list delete the server refused', () {
    late _Lists remote;
    late ListRepository lists;
    late FakeConnectivityService connectivity;
    late OutboxCoordinator sync;
    late String listId;

    Future<List<String>> names() async =>
        [for (final l in await lists.getListsByGroupOnce(_groupId)) l.name];

    setUp(() async {
      remote = _Lists();
      lists = ListRepository(db: db, remote: remote, autoSync: false);
      connectivity = FakeConnectivityService();
      sync = OutboxCoordinator(
        db: db,
        connectivity: connectivity,
        listRepo: lists,
        financeRepo: FinanceRepository(db: db, remote: FakeFinanceService()),
        recipeRepo: RecipeRepository(db: db, remote: RecipeServer()),
        choreRepo: ChoreRepository(db: db, remote: FakeChoreService()),
        pinwallRepo: PinwallRepository(db: db, remote: PinwallServer()),
      );
      listId = (await remote.createList(
              const CreateListRequest(groupId: _groupId, name: 'Weekend')))
          .id;
      await lists.refreshLists(_groupId);

      await lists.deleteListOfflineFirst(listId);
      expect(await names(), isEmpty, reason: 'hidden while on its way');
      await lists.drainOutboxOnce();
      expect(remote.deletes, [listId]);
      expect(await db.outboxFailedCount(), 1);
    });

    tearDown(() {
      sync.dispose();
      connectivity.dispose();
      lists.dispose();
    });

    Future<String> failedOpId() async =>
        (await db.getOutboxOpsByType('deleteList')).single.id;

    test('shows the list again after a refresh', () async {
      await lists.refreshLists(_groupId);

      expect(await names(), ['Weekend']);
      expect(await db.outboxFailedCount(), 1, reason: 'in the sync sheet');
    });

    test('Discard drops the failed delete and keeps the list', () async {
      await lists.refreshLists(_groupId);
      await sync.discardFailedOp(await failedOpId());
      await lists.refreshLists(_groupId);

      expect(await db.outboxCount(), 0);
      expect(await names(), ['Weekend']);
      expect(remote.lists.keys, [listId]);
    });

    test('Retry sends the delete again and the list goes', () async {
      await lists.refreshLists(_groupId);
      remote.refuseDeletes = false;
      await sync.retryOp(await failedOpId());

      expect(remote.deletes, [listId, listId]);
      expect(remote.lists, isEmpty);
      expect(await db.outboxCount(), 0);
      expect(await names(), isEmpty);
    });
  });

  test('a note whose delete the server refused shows again after a refresh',
      () async {
    final remote = _Notes();
    final pinwall = PinwallRepository(db: db, remote: remote);
    final post = await remote.createPost(_groupId, content: 'Bring chairs');
    await pinwall.refreshPosts(_groupId);

    await pinwall.deletePostOfflineFirst(_groupId, post.id);
    await pinwall.drainOutboxOnce();
    expect(await db.outboxFailedCount(), 1);
    await pinwall.refreshPosts(_groupId);

    expect([for (final p in await pinwall.getPostsOnce(_groupId)) p.id],
        [post.id]);
  });

  test('a chore whose delete the server refused shows again after a refresh',
      () async {
    final remote = _Chores()
      ..currentChores = [
        CurrentChore(
          chore: Chore(
            id: 'server-chore-1',
            groupId: _groupId,
            name: 'Water plants',
            rotationType: 'none',
            frequency: 'weekly',
            isActive: true,
            createdAt: DateTime.utc(2026, 10, 1),
            updatedAt: DateTime.utc(2026, 10, 1),
          ),
          dueStatus: 'later',
          assignedToMe: false,
        ),
      ];
    final chores = ChoreRepository(db: db, remote: remote, onLocalWrite: () {});
    await chores.refreshCurrentChores(_groupId);

    await chores.deleteOfflineFirst('server-chore-1', groupId: _groupId);
    await chores.drainOutboxOnce();
    expect(await db.outboxFailedCount(), 1);
    await chores.refreshCurrentChores(_groupId);

    expect([
      for (final c in await chores.getCurrentChoresOnce(_groupId)) c.chore.id
    ], [
      'server-chore-1'
    ]);

    remote.refuseDeletes = false;
    await _retry(db, chores.drainOutboxOnce);
    expect(await db.outboxCount(), 0);
    expect(await chores.getCurrentChoresOnce(_groupId), isEmpty);
  });

  test('an expense whose delete the server refused shows again after a refresh',
      () async {
    final remote = _Money()
      ..expenses.add(api.Expense(
        id: 'server-expense-1',
        groupId: _groupId,
        payerId: 'u1',
        amount: 3000,
        baseAmount: 3000,
        description: 'Groceries',
        category: 'food',
        currency: 'EUR',
        date: DateTime.utc(2026, 12, 1),
        createdAt: DateTime.utc(2026, 12, 1),
        updatedAt: DateTime.utc(2026, 12, 1),
      ));
    final money = FinanceRepository(db: db, remote: remote, autoSync: false);
    await money.refreshGroup(_groupId);

    await money.deleteExpenseOfflineFirst('server-expense-1');
    await money.drainOutboxOnce();
    expect(await db.outboxFailedCount(), 1);
    await money.refreshGroup(_groupId);

    expect([for (final e in await db.getExpensesByGroupOnce(_groupId)) e.id],
        ['server-expense-1']);

    remote.refuseDeletes = false;
    await _retry(db, money.drainOutboxOnce);
    expect(await db.outboxCount(), 0);
    expect(await db.getExpensesByGroupOnce(_groupId), isEmpty);
  });

  test('a meal whose removal the server refused shows again after a refresh',
      () async {
    final meals = MealPlanRepository(db: db, remote: _Meals(), autoSync: false);
    Future<List<MealPlan>> week() =>
        meals.load(_groupId, from: '2026-10-12', to: '2026-10-18');
    final plan = (await week()).single;

    await meals.deleteOfflineFirst(plan);
    await meals.drainOutboxOnce();
    expect(await db.outboxFailedCount(), 1);

    expect([for (final p in await week()) p.id], ['server-meal-1']);
  });

  test(
      'a settlement whose cancel the server refused shows again after a '
      'refresh, and goes once a Retry gets the cancel through', () async {
    final remote = _Settlements()
      ..settlements = [
        api.Settlement(
          id: 'server-settlement-1',
          groupId: _groupId,
          fromUserId: 'u1',
          toUserId: 'u2',
          amount: 1500,
          status: api.SettlementStatus.pending,
          createdBy: 'u1',
          createdAt: DateTime.utc(2026, 12, 1),
        ),
      ];
    final money = FinanceRepository(db: db, remote: remote, autoSync: false);
    Future<List<String>> shown() async =>
        [for (final s in await money.getSettlementsOnce(_groupId)) s.id];
    await money.loadSettlements(_groupId);

    await money.cancelSettlementOfflineFirst(_groupId, 'server-settlement-1');
    expect(await shown(), isEmpty, reason: 'gone while on its way');
    await money.drainOutboxOnce();
    expect(await db.outboxFailedCount(), 1);
    await money.loadSettlements(_groupId);
    expect(await shown(), ['server-settlement-1']);

    remote.refuseCancels = false;
    await _retry(db, money.drainOutboxOnce);
    expect(await db.outboxCount(), 0);
    expect(await shown(), isEmpty);
  });
}
