import 'package:drift/native.dart';
import 'package:drift/drift.dart' as drift;
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/finance_models.dart' as api;
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/chore_service.dart';
import 'package:mitlist/services/outbox_coordinator.dart';
import 'package:mitlist/services/pinwall_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fakes.dart';

// ---------------------------------------------------------------------------
// Minimal concrete-class fakes for repo constructors (no real network I/O).
// ---------------------------------------------------------------------------

class _FakeRecipeService implements RecipeService {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw UnimplementedError('${i.memberName}');
}

class _FakeChoreService implements ChoreService {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw UnimplementedError('${i.memberName}');
}

class _FakePinwallService implements PinwallService {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw UnimplementedError('${i.memberName}');
}

/// Answers a refresh of the expense list with [expenses].
class _ServerFinanceService extends FakeFinanceService {
  List<api.Expense> expenses = [];

  @override
  Future<List<api.Expense>> listExpenses(String groupId,
      {int limit = 50, int offset = 0}) async {
    return expenses;
  }

  @override
  Future<api.FinanceSummary> getFinanceSummary(String groupId) async =>
      const api.FinanceSummary(balances: [], reimbursements: []);
}

/// Answers a refresh of the board with [posts].
class _ServerPinwallService implements PinwallService {
  List<PinwallPost> posts = [];

  @override
  Future<List<PinwallPost>> listPosts(String groupId,
      {int limit = 50, int offset = 0}) async {
    return offset == 0 ? posts : const [];
  }

  @override
  dynamic noSuchMethod(Invocation i) =>
      throw UnimplementedError('${i.memberName}');
}

// ---------------------------------------------------------------------------
// Spy wrappers — override drainOutboxOnce to record call counts without hitting
// real API or DB logic.
// ---------------------------------------------------------------------------

class _SpyListRepository extends ListRepository {
  int drainCalls = 0;

  _SpyListRepository(AppDatabase db) : super(db: db, remote: FakeListService());

  @override
  Future<void> drainOutboxOnce() async => drainCalls++;
}

class _SpyFinanceRepository extends FinanceRepository {
  int drainCalls = 0;

  _SpyFinanceRepository(AppDatabase db)
      : super(db: db, remote: FakeFinanceService());

  @override
  Future<void> drainOutboxOnce() async => drainCalls++;
}

class _SpyRecipeRepository extends RecipeRepository {
  int drainCalls = 0;

  _SpyRecipeRepository(AppDatabase db)
      : super(db: db, remote: _FakeRecipeService());

  @override
  Future<void> drainOutboxOnce() async => drainCalls++;
}

class _SpyChoreRepository extends ChoreRepository {
  int drainCalls = 0;

  _SpyChoreRepository(AppDatabase db)
      : super(db: db, remote: _FakeChoreService());

  @override
  Future<void> drainOutboxOnce() async => drainCalls++;
}

class _SpyPinwallRepository extends PinwallRepository {
  int drainCalls = 0;

  _SpyPinwallRepository(AppDatabase db)
      : super(db: db, remote: _FakePinwallService());

  @override
  Future<void> drainOutboxOnce() async => drainCalls++;
}

// ---------------------------------------------------------------------------
// Test helpers
// ---------------------------------------------------------------------------

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

typedef _Spies = ({
  _SpyListRepository list,
  _SpyFinanceRepository finance,
  _SpyRecipeRepository recipe,
  _SpyChoreRepository chore,
  _SpyPinwallRepository pinwall,
});

({OutboxCoordinator coordinator, _Spies spies, AppDatabase db}) _build(
    FakeConnectivityService connectivity) {
  final db = _memoryDb();
  final spies = (
    list: _SpyListRepository(db),
    finance: _SpyFinanceRepository(db),
    recipe: _SpyRecipeRepository(db),
    chore: _SpyChoreRepository(db),
    pinwall: _SpyPinwallRepository(db),
  );
  final coordinator = OutboxCoordinator(
    db: db,
    connectivity: connectivity,
    listRepo: spies.list,
    financeRepo: spies.finance,
    recipeRepo: spies.recipe,
    choreRepo: spies.chore,
    pinwallRepo: spies.pinwall,
  );
  return (coordinator: coordinator, spies: spies, db: db);
}

/// The coordinator's dead-letter threshold (the default of
/// `outboxPendingCount`).
const kOutboxMaxAttemptsForTest = 10;

/// Sends every list change on a pass.
class _SendingListRepository extends _SpyListRepository {
  _SendingListRepository(this._db) : super(_db);
  final AppDatabase _db;

  @override
  Future<void> drainOutboxOnce() async {
    drainCalls++;
    for (final op in await _db.getOutboxOpsByType('updateItem')) {
      await _db.deleteOutboxOp(op.id);
    }
  }
}

/// Sends the expense, and only then can the line that names it say so: the
/// link follows as a change of its own, after the lists had their turn.
class _ExpenseThenLinkRepository extends _SpyFinanceRepository {
  _ExpenseThenLinkRepository(this._db) : super(_db);
  final AppDatabase _db;

  @override
  Future<void> drainOutboxOnce() async {
    drainCalls++;
    for (final op in await _db.getOutboxOpsByType('createExpense')) {
      await _db.deleteOutboxOp(op.id);
      await _db.enqueueOutbox(
          id: 'link-of-${op.id}',
          type: 'updateItem',
          payload: {'listId': 'l1', 'itemId': 'i1'},
          entityType: 'listItem',
          entityId: 'i1');
    }
  }
}

void main() {
  group('sendEverythingQueued —', () {
    OutboxCoordinator build(AppDatabase db, FakeConnectivityService net,
            {required ListRepository lists,
            required FinanceRepository money}) =>
        OutboxCoordinator(
          db: db,
          connectivity: net,
          listRepo: lists,
          financeRepo: money,
          recipeRepo: _SpyRecipeRepository(db),
          choreRepo: _SpyChoreRepository(db),
          pinwallRepo: _SpyPinwallRepository(db),
        );

    Future<void> queueExpense(AppDatabase db) => db.enqueueOutbox(
        id: 'expense',
        type: 'createExpense',
        payload: {'tempId': 'x1'},
        entityType: 'expense',
        entityId: 'x1');

    test('what a sent change queues behind it goes too', () async {
      final db = _memoryDb();
      addTearDown(db.close);
      final net = FakeConnectivityService(initiallyOnline: true);
      addTearDown(net.dispose);
      final lists = _SendingListRepository(db);
      final coordinator =
          build(db, net, lists: lists, money: _ExpenseThenLinkRepository(db));
      addTearDown(coordinator.dispose);
      await queueExpense(db);

      await coordinator.sendEverythingQueued();

      expect(await db.outboxPendingIds(), isEmpty);
      expect(lists.drainCalls, 2);
    });

    test('ends when a pass sends nothing', () async {
      final db = _memoryDb();
      addTearDown(db.close);
      final net = FakeConnectivityService(initiallyOnline: true);
      addTearDown(net.dispose);
      final lists = _SpyListRepository(db);
      final coordinator =
          build(db, net, lists: lists, money: _SpyFinanceRepository(db));
      addTearDown(coordinator.dispose);
      await queueExpense(db);

      await coordinator.sendEverythingQueued();

      expect(lists.drainCalls, 1);
      expect(await db.outboxPendingIds(), {'expense'});
    });
  });

  group('OutboxCoordinator —', () {
    late FakeConnectivityService connectivity;

    setUp(() {
      connectivity = FakeConnectivityService(initiallyOnline: false);
    });

    tearDown(() => connectivity.dispose());

    // -------------------------------------------------------------------------
    // Case 1: drain() while offline — no repos drained
    // -------------------------------------------------------------------------
    test('drain() while offline: no repo drainOutboxOnce calls made', () async {
      final (:coordinator, :spies, :db) = _build(connectivity);
      addTearDown(db.close);

      await coordinator.drain();

      expect(spies.list.drainCalls, equals(0));
      expect(spies.finance.drainCalls, equals(0));
      expect(spies.recipe.drainCalls, equals(0));
      expect(spies.chore.drainCalls, equals(0));
      expect(spies.pinwall.drainCalls, equals(0));
    });

    // -------------------------------------------------------------------------
    // Case 2: drain() while online — all repos drained in order
    // -------------------------------------------------------------------------
    test('drain() while online: all repos drained exactly once', () async {
      connectivity = FakeConnectivityService(initiallyOnline: true);
      final (:coordinator, :spies, :db) = _build(connectivity);
      addTearDown(db.close);

      await coordinator.drain();

      expect(spies.list.drainCalls, equals(1));
      expect(spies.finance.drainCalls, equals(1));
      expect(spies.recipe.drainCalls, equals(1));
      expect(spies.chore.drainCalls, equals(1));
      expect(spies.pinwall.drainCalls, equals(1));
    });

    // -------------------------------------------------------------------------
    // Case 3: _isDraining guard — two concurrent drain() calls collapse to one
    //
    // Fix: _isDraining is set to true BEFORE the first await (isOnline()), so
    // the second synchronous call hits the guard and returns immediately.
    // -------------------------------------------------------------------------
    test(
        'two concurrent drain() calls collapse to one (_isDraining set before await)',
        () async {
      connectivity = FakeConnectivityService(initiallyOnline: true);
      final (:coordinator, :spies, :db) = _build(connectivity);
      addTearDown(db.close);

      // Launch two drains without awaiting the first.
      final f1 = coordinator.drain();
      final f2 = coordinator.drain();
      await Future.wait([f1, f2]);

      // Fixed: _isDraining is set before isOnline(), so the second call is
      // blocked and each repo is drained exactly once.
      expect(spies.list.drainCalls, equals(1),
          reason: '_isDraining is set before isOnline() so the second call '
              'is blocked; each repo should drain exactly once');
      expect(spies.finance.drainCalls, equals(1));
    });

    // -------------------------------------------------------------------------
    // Case 4: connectivity emits online → drain triggered automatically
    // -------------------------------------------------------------------------
    test('start(): connectivity coming online triggers a drain', () async {
      connectivity = FakeConnectivityService(initiallyOnline: false);
      final (:coordinator, :spies, :db) = _build(connectivity);
      addTearDown(db.close);

      coordinator.start();
      // Give the initial isOnline() check time to run (offline, so no drain).
      await Future<void>.delayed(Duration.zero);

      expect(spies.list.drainCalls, equals(0));

      // Emit online signal.
      connectivity.setOnline(true);
      // Let the async listener fire and drain complete.
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(spies.list.drainCalls, equals(1),
          reason: 'coming online should trigger one drain pass');
      expect(spies.finance.drainCalls, equals(1));
    });

    // -------------------------------------------------------------------------
    // Case 5: start() initial drain when already online
    // -------------------------------------------------------------------------
    test('start(): triggers initial drain if already online at startup',
        () async {
      connectivity = FakeConnectivityService(initiallyOnline: true);
      final (:coordinator, :spies, :db) = _build(connectivity);
      addTearDown(db.close);

      coordinator.start();
      // Allow the async isOnline() future to resolve.
      await Future<void>.delayed(Duration.zero);
      // Drain is async too, give it another tick.
      await Future<void>.delayed(Duration.zero);

      expect(spies.list.drainCalls, greaterThanOrEqualTo(1),
          reason: 'start() should drain immediately if already online');
    });

    // -------------------------------------------------------------------------
    // Case 5b: only still-queued ops re-arm the follow-up drain. A
    // dead-lettered op waits for an explicit retry; counting it kept a drain
    // and a probe running every five seconds for the life of the app.
    // -------------------------------------------------------------------------
    test('a dead-lettered op does not keep re-arming drains', () async {
      connectivity = FakeConnectivityService(initiallyOnline: true);
      final failed = _build(connectivity);
      final pending = _build(connectivity);
      addTearDown(failed.db.close);
      addTearDown(pending.db.close);
      addTearDown(failed.coordinator.dispose);
      addTearDown(pending.coordinator.dispose);

      Future<void> enqueue(AppDatabase db) => db.enqueueOutbox(
            id: 'op-1',
            type: 'createItem',
            payload: const {'listId': 'l1'},
          );
      await enqueue(failed.db);
      await failed.db.markOutboxPermanentFailure('op-1',
          threshold: kOutboxMaxAttemptsForTest);
      await enqueue(pending.db);

      await failed.coordinator.drain();
      await pending.coordinator.drain();
      // The follow-up is scheduled five seconds out.
      await Future<void>.delayed(const Duration(milliseconds: 5500));

      expect(failed.spies.list.drainCalls, 1);
      expect(pending.spies.list.drainCalls, greaterThanOrEqualTo(2));
    });

    // -------------------------------------------------------------------------
    // Case 6: dispose() cleans up without error (pins current dispose behavior)
    // -------------------------------------------------------------------------
    test('dispose() does not throw', () async {
      final (:coordinator, :spies, :db) = _build(connectivity);
      addTearDown(db.close);

      coordinator.start();
      expect(() => coordinator.dispose(), returnsNormally);
    });
  });

  // Giving up on a failed edit, move or delete must put the server's version
  // back on screen, not leave the abandoned local change there.
  group('discardFailedOp —', () {
    const groupId = 'g1';
    late AppDatabase db;
    late FakeConnectivityService connectivity;
    late _ServerFinanceService financeRemote;
    late _ServerPinwallService pinwallRemote;
    late FakeChoreService choreRemote;
    late FinanceRepository finance;
    late PinwallRepository pinwall;
    late ChoreRepository chores;
    late OutboxCoordinator coordinator;

    setUp(() {
      db = _memoryDb();
      connectivity = FakeConnectivityService(initiallyOnline: false);
      financeRemote = _ServerFinanceService();
      pinwallRemote = _ServerPinwallService();
      choreRemote = FakeChoreService();
      finance = FinanceRepository(
        db: db,
        remote: financeRemote,
        autoSync: false,
      );
      pinwall = PinwallRepository(
        db: db,
        remote: pinwallRemote,
        onLocalWrite: () {},
      );
      chores = ChoreRepository(
        db: db,
        remote: choreRemote,
        onLocalWrite: () {},
      );
      coordinator = OutboxCoordinator(
        db: db,
        connectivity: connectivity,
        listRepo: _SpyListRepository(db),
        financeRepo: finance,
        recipeRepo: _SpyRecipeRepository(db),
        choreRepo: chores,
        pinwallRepo: pinwall,
      );
    });

    tearDown(() async {
      coordinator.dispose();
      connectivity.dispose();
      await db.close();
    });

    api.Expense groceries() => api.Expense(
          id: 'e1',
          groupId: groupId,
          payerId: 'u1',
          amount: 3000,
          baseAmount: 3000,
          description: 'Groceries',
          category: 'food',
          currency: 'EUR',
          date: DateTime.utc(2026, 12, 1),
          createdAt: DateTime.utc(2026, 12, 1),
          updatedAt: DateTime.utc(2026, 12, 1),
        );

    test('discarding a failed add drops the changes that waited on it',
        () async {
      for (final (id, type) in [
        ('op-add', 'createItem'),
        ('op-tick', 'updateItem'),
      ]) {
        await db.enqueueOutbox(
          id: id,
          type: type,
          payload: {'listId': 'l1', 'itemId': 'tmp-1', 'tempId': 'tmp-1'},
          idempotencyKey: id,
          entityType: 'listItem',
          entityId: 'tmp-1',
        );
        await db.markOutboxPermanentFailure(id, error: 'refused');
      }

      await coordinator.discardFailedOp('op-add');

      expect(await db.getFailedOutboxOps(), isEmpty,
          reason: 'a tick of an item that was never made cannot be sent');
    });

    test('a discard cut short half way has changed nothing', () async {
      for (final (id, type) in [
        ('op-add', 'createExpense'),
        ('op-edit', 'updateExpense'),
      ]) {
        await db.enqueueOutbox(
          id: id,
          type: type,
          payload: {'localId': 'e1', 'expenseId': 'e1', 'groupId': groupId},
          idempotencyKey: id,
          entityType: 'expense',
          entityId: 'e1',
        );
      }
      // The app dies as the last of it is written.
      await db.customStatement('CREATE TRIGGER killed BEFORE DELETE ON '
          "outbox_ops WHEN old.id = 'op-edit' "
          "BEGIN SELECT RAISE(ABORT, 'killed'); END");

      await expectLater(
          coordinator.discardFailedOp('op-add'), throwsA(anything));

      expect(await db.outboxCount(), 2,
          reason: 'an edit left alone would name what was never made');
    });

    test('discarding a failed amount add drops its item and what waited on it',
        () async {
      await db.upsertListItemsRows([
        ListItemsTableCompanion(
          id: const drift.Value('tmp-2'),
          listId: const drift.Value('l1'),
          name: const drift.Value('bad'),
          quantity: const drift.Value(2.0),
          unit: const drift.Value(''),
          checked: const drift.Value(false),
          position: const drift.Value(0),
          createdAt: drift.Value(DateTime.utc(2026, 12, 1)),
          updatedAt: drift.Value(DateTime.utc(2026, 12, 1)),
        ),
      ]);
      for (final (id, type) in [
        ('op-amount', 'addItemAmount'),
        ('op-tick-2', 'updateItem'),
      ]) {
        await db.enqueueOutbox(
          id: id,
          type: type,
          payload: {'listId': 'l1', 'itemId': 'tmp-2', 'tempId': 'tmp-2'},
          idempotencyKey: id,
          entityType: 'listItem',
          entityId: 'tmp-2',
        );
        await db.markOutboxPermanentFailure(id, error: 'refused');
      }

      await coordinator.discardFailedOp('op-amount');

      expect(await db.getFailedOutboxOps(), isEmpty);
      expect(await db.getItemsByListOnce('l1'), isEmpty,
          reason: 'the server will never have it');
    });

    test('a discarded expense edit shows the server copy again', () async {
      financeRemote.expenses = [groceries()];
      await finance.refreshGroup(groupId);
      const mine = api.UpdateExpenseRequest(description: 'Mine');
      await finance.updateExpenseOfflineFirst('e1', mine);
      final op = (await db.getOutboxOpsByType('updateExpense')).single;

      await coordinator.discardFailedOp(op.id);

      final rows = await finance.getExpensesByGroupOnce(groupId);
      expect(rows.single.description, 'Groceries');
    });

    test('a discarded expense delete brings the expense back', () async {
      financeRemote.expenses = [groceries()];
      await finance.refreshGroup(groupId);
      await finance.deleteExpenseOfflineFirst('e1');
      final op = (await db.getOutboxOpsByType('deleteExpense')).single;

      await coordinator.discardFailedOp(op.id);

      final rows = await finance.getExpensesByGroupOnce(groupId);
      expect(rows.map((e) => e.id), ['e1']);
    });

    test('a discarded note edit and move show the server note again', () async {
      pinwallRemote.posts = [
        PinwallPost(
          id: 'p1',
          groupId: groupId,
          userId: 'u1',
          content: 'Milk',
          createdAt: DateTime.utc(2026, 12, 1),
          posX: 10,
          posY: 20,
        ),
      ];
      await pinwall.refreshPosts(groupId);
      await pinwall.updatePostOfflineFirst(
        groupId,
        'p1',
        content: 'Oat milk',
        color: '',
        size: '',
      );
      await pinwall.updatePostPositionOfflineFirst(groupId, 'p1', 300, 400);

      for (final op in await db.getOutboxBatch()) {
        await coordinator.discardFailedOp(op.id);
      }

      final post = (await pinwall.getPostsOnce(groupId)).single;
      expect(post.content, 'Milk');
      expect((post.posX, post.posY), (10.0, 20.0));
    });

    test('a discarded completion puts the chore back to do', () async {
      final created = DateTime.utc(2026, 12, 1);
      choreRemote.currentChores = [
        CurrentChore(
          chore: Chore(
            id: 'c1',
            groupId: groupId,
            name: 'Bins',
            rotationType: 'none',
            frequency: 'weekly',
            isActive: true,
            createdAt: created,
            updatedAt: created,
          ),
          pendingAssignment: ChoreAssignment(
            id: 'a1',
            choreId: 'c1',
            userId: 'u1',
            status: 'pending',
            dueDate: created,
            assignedAt: created,
            completedAt: null,
          ),
          dueStatus: 'overdue',
          assignedToMe: true,
        ),
      ];
      await chores.refreshCurrentChores(groupId);
      await chores.completeOfflineFirst('c1', groupId: groupId);
      final op = (await db.getOutboxOpsByType('completeChore')).single;

      await coordinator.discardFailedOp(op.id);

      final chore = (await chores.getCurrentChoresOnce(groupId)).single;
      expect(chore.pendingAssignment!.status, 'pending');
    });
  });
}
