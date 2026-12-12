import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;

import '../support/fakes.dart';
import '../support/unanswered_server.dart';

// Something made offline whose create went out but whose answer never came
// back (a timeout, a dropped connection) may exist on the server: the
// request carries an idempotency key, and the server applied it. Deleting
// it before the retry must not just drop the queued create, or the server
// copy stays forever. The create is retried (the key answers with the copy
// the server already made) and the delete follows it.

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

const _groupId = 'group-1';

class _Money extends FakeFinanceService {
  final server = IdempotentServer();
  final expenses = <String>{};
  final payments = <String>{};
  final rules = <String>{};
  var _next = 0;

  @override
  Future<Expense> createExpense(CreateExpenseRequest req,
          {String? idempotencyKey}) =>
      server.write('/expenses', idempotencyKey, req.toJson(), () async {
        final expense = await super.createExpense(req);
        expenses.add(expense.id);
        return expense;
      });

  @override
  Future<void> deleteExpense(String id, {String? idempotencyKey}) async {
    if (!expenses.remove(id)) throw notFound('/expenses/$id');
  }

  @override
  Future<Settlement> createGroupSettlement(
          String groupId, CreateSettlementRequest req,
          {String? idempotencyKey}) =>
      server.write('/settlements', idempotencyKey, req.toJson(), () async {
        final payment = await super.createGroupSettlement(groupId, req);
        payments.add(payment.id);
        return payment;
      });

  @override
  Future<void> cancelSettlement(String settlementId,
      {String? idempotencyKey}) async {
    if (!payments.remove(settlementId)) {
      throw notFound('/finance/settlements/$settlementId');
    }
  }

  @override
  Future<RecurringExpense> createRecurringExpense(
          CreateRecurringExpenseRequest req,
          {String? idempotencyKey}) =>
      server.write('/recurring-expenses', idempotencyKey, req.toJson(),
          () async {
        final rule = RecurringExpense(
          id: 'server-rule-${++_next}',
          groupId: req.groupId,
          payerId: req.payerId,
          amount: req.amount,
          description: req.description,
          category: req.category,
          currency: req.currency ?? 'EUR',
          frequency: req.frequency,
          nextDue: req.nextDue,
          isActive: req.isActive,
          createdAt: DateTime.utc(2026, 1, 1),
        );
        rules.add(rule.id);
        return rule;
      });

  @override
  Future<void> deleteRecurringExpense(String id,
      {String? idempotencyKey}) async {
    if (!rules.remove(id)) throw notFound('/recurring-expenses/$id');
  }
}

class _Chores extends FakeChoreService {
  final server = IdempotentServer();
  final chores = <String>{};
  var _next = 0;

  @override
  Future<Chore> createChore(CreateChoreRequest req, {String? idempotencyKey}) =>
      server.write('/chores', idempotencyKey, req.toJson(), () async {
        createdChoreId = 'server-chore-${++_next}';
        final chore = await super.createChore(req);
        chores.add(chore.id);
        return chore;
      });

  @override
  Future<void> deleteChore(String id, {String? idempotencyKey}) async {
    if (!chores.remove(id)) throw notFound('/chores/$id');
  }
}

void main() {
  late AppDatabase db;

  setUp(() => db = _memoryDb());
  tearDown(() => db.close());

  group('money', () {
    late _Money remote;
    late FinanceRepository repo;

    setUp(() {
      remote = _Money();
      repo = FinanceRepository(db: db, remote: remote, autoSync: false);
    });

    test('an expense deleted after its create went unanswered is not kept',
        () async {
      final local = await repo.createExpenseOfflineFirst(CreateExpenseRequest(
        groupId: _groupId,
        payerId: 'payer-1',
        amount: 2500,
        baseAmount: 2500,
        fxRate: 1,
        description: 'Groceries',
        category: 'food',
        currency: 'EUR',
        notes: '',
        date: DateTime.utc(2026, 1, 15),
      ));
      remote.server.loseNextAnswer = true;
      await repo.drainOutboxOnce();
      expect(remote.expenses, hasLength(1));

      await repo.deleteExpenseOfflineFirst(local.id);
      await afterBackoff(repo.drainOutboxOnce);

      expect(remote.expenses, isEmpty);
      expect(await db.getExpensesByGroupOnce(_groupId), isEmpty);
      expect(await db.outboxCount(), 0);
    });

    test('a payment cancelled after its create went unanswered is not kept',
        () async {
      final local = await repo.recordSettlementOfflineFirst(
        groupId: _groupId,
        req: CreateSettlementRequest(
          groupId: _groupId,
          fromUserId: 'u1',
          toUserId: 'u2',
          amount: 1200,
        ),
        createdBy: 'u1',
      );
      remote.server.loseNextAnswer = true;
      await repo.drainOutboxOnce();
      expect(remote.payments, hasLength(1));

      await repo.cancelSettlementOfflineFirst(_groupId, local.id);
      await afterBackoff(repo.drainOutboxOnce);

      expect(remote.payments, isEmpty);
      expect(await repo.getSettlementsOnce(_groupId), isEmpty);
      expect(await db.outboxCount(), 0);
    });

    test(
        'a recurring expense deleted after its create went unanswered is not '
        'kept', () async {
      final local = await repo.createRecurringExpenseOfflineFirst(
        CreateRecurringExpenseRequest(
          groupId: _groupId,
          payerId: 'payer-1',
          amount: 1500,
          description: 'Internet',
          currency: 'EUR',
          nextDue: DateTime.utc(2026, 2, 3),
          splitMode: 'equal',
          splitInputs: const [RecurringSplitInput(userId: 'payer-1')],
        ),
      );
      remote.server.loseNextAnswer = true;
      await repo.drainOutboxOnce();
      expect(remote.rules, hasLength(1));

      await repo.deleteRecurringExpenseOfflineFirst(_groupId, local.id);
      await afterBackoff(repo.drainOutboxOnce);

      expect(remote.rules, isEmpty);
      expect(await db.outboxCount(), 0);
    });
  });

  test('a list deleted after its create went unanswered is not kept', () async {
    final remote = ListServer();
    final repo = ListRepository(db: db, remote: remote, autoSync: false);
    addTearDown(repo.dispose);
    final local = await repo.createListOfflineFirst(
        const CreateListRequest(groupId: _groupId, name: 'Weekend'));
    remote.server.loseNextAnswer = true;
    await repo.drainOutboxOnce();
    expect(remote.lists, hasLength(1));

    await repo.deleteListOfflineFirst(local.id);
    await afterBackoff(repo.drainOutboxOnce);

    expect(remote.lists, isEmpty);
    expect(await repo.getListsByGroupOnce(_groupId), isEmpty);
    expect(await db.outboxCount(), 0);
  });

  test('a note unpinned after its create went unanswered is not kept',
      () async {
    final remote = PinwallServer();
    final repo = PinwallRepository(db: db, remote: remote);
    final tempId = await repo.createPostOfflineFirst(_groupId,
        content: 'Buy milk', userId: 'u1');
    remote.server.loseNextAnswer = true;
    await repo.drainOutboxOnce();
    expect(remote.posts, hasLength(1));

    await repo.deletePostOfflineFirst(_groupId, tempId);
    await afterBackoff(repo.drainOutboxOnce);

    expect(remote.posts, isEmpty);
    expect(await repo.getPostsOnce(_groupId), isEmpty);
    expect(await db.outboxCount(), 0);
  });

  test('a recipe deleted after its create went unanswered is not kept',
      () async {
    final remote = RecipeServer();
    final repo = RecipeRepository(db: db, remote: remote, autoSync: false);
    final local = await repo
        .createRecipeOfflineFirst(const CreateRecipeRequest(title: 'Stew'));
    remote.server.loseNextAnswer = true;
    await repo.drainOutboxOnce();
    expect(remote.recipes, hasLength(1));

    await repo.deleteRecipeOfflineFirst(local.id);
    await afterBackoff(repo.drainOutboxOnce);

    expect(remote.recipes, isEmpty);
    expect(await db.outboxCount(), 0);
  });

  test('a chore deleted after its create went unanswered is not kept',
      () async {
    final remote = _Chores();
    final repo = ChoreRepository(db: db, remote: remote, onLocalWrite: () {});
    final created = await repo.createOfflineFirst(
        const CreateChoreRequest(groupId: _groupId, name: 'Dishes'));
    remote.server.loseNextAnswer = true;
    await repo.drainOutboxOnce();
    expect(remote.chores, hasLength(1));

    await repo.deleteOfflineFirst(created.chore.id, groupId: _groupId);
    await afterBackoff(repo.drainOutboxOnce);

    expect(remote.chores, isEmpty);
    expect(await repo.getCurrentChoresOnce(_groupId), isEmpty);
    expect(await db.outboxCount(), 0);
  });

  test('a never-sent expense is deleted without a request', () async {
    final remote = _Money();
    final repo = FinanceRepository(db: db, remote: remote, autoSync: false);
    final local = await repo.createExpenseOfflineFirst(CreateExpenseRequest(
      groupId: _groupId,
      payerId: 'payer-1',
      amount: 900,
      baseAmount: 900,
      fxRate: 1,
      description: 'Bread',
      category: 'food',
      currency: 'EUR',
      notes: '',
      date: DateTime.utc(2026, 1, 15),
    ));

    await repo.deleteExpenseOfflineFirst(local.id);
    await repo.drainOutboxOnce();

    expect(remote.createCalls, isEmpty);
    expect(await db.outboxCount(), 0);
  });
}
