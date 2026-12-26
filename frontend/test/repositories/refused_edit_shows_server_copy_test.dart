import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/finance_models.dart' as api;
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;

import '../support/fakes.dart';
import '../support/unanswered_server.dart';

// An edit the server refused (a 4xx: not allowed, say) changed nothing there.
// It waits in the sync sheet for Retry or Discard, and meanwhile the screen
// shows the thing as the server holds it, as it does for a refused delete
// (refused_delete_shows_server_copy_test.dart). A Retry that gets through
// shows the edit again.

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

/// Retry on the one failed op, as the sync sheet's Retry does, then the
/// drain that sends it.
Future<void> _retry(AppDatabase db, Future<void> Function() drain) async {
  expect(await db.outboxFailedCount(), 1);
  await db.resetFailedOutboxOps();
  await drain();
  expect(await db.outboxCount(), 0, reason: 'the retried edit went through');
}

ChoreAssignment _turn({String status = 'pending', DateTime? due}) =>
    ChoreAssignment(
      id: 'turn-1',
      choreId: 'server-chore-1',
      userId: 'u1',
      status: status,
      dueDate: due ?? DateTime.utc(2026, 12, 14),
      assignedAt: DateTime.utc(2026, 12, 1),
      completedAt: null,
    );

class _Chores extends FakeChoreService {
  bool refuse = true;

  void _answer(String id, ChoreAssignment turn) {
    if (refuse) throw _forbidden('/chores/$id');
    currentChores = [
      for (final c in currentChores!)
        CurrentChore(
          chore: c.chore,
          pendingAssignment: turn,
          dueStatus: c.dueStatus,
          assignedToMe: c.assignedToMe,
        ),
    ];
  }

  @override
  Future<void> completeChore(String id,
          {String? notes,
          String? doneBy,
          String? assignmentId,
          DateTime? completedAt,
          String? idempotencyKey}) async =>
      _answer(id, _turn(status: 'completed'));

  @override
  Future<void> skipChore(String id,
          {String? skipReason,
          String? assignmentId,
          DateTime? completedAt,
          String? idempotencyKey}) async =>
      _answer(id, _turn(status: 'skipped'));

  @override
  Future<void> rescheduleChore(String id,
          {DateTime? dueDate,
          String? assigneeId,
          String? idempotencyKey}) async =>
      _answer(id, _turn(due: dueDate));
}

class _Notes extends PinwallServer {
  bool refuse = true;

  @override
  Future<PinwallPost> updatePost(
    String groupId,
    String postId, {
    String? content,
    String? color,
    String? size,
    PinwallReminderEdit? reminder,
    String? idempotencyKey,
  }) async {
    if (refuse) throw _forbidden('/pinwall/$postId');
    return posts[postId] =
        PinwallPost.fromJson({...posts[postId]!.toJson(), 'content': content});
  }

  @override
  Future<PinwallPost> updatePostPosition(
    String groupId,
    String postId, {
    required double x,
    required double y,
    String? idempotencyKey,
  }) async {
    if (refuse) throw _forbidden('/pinwall/$postId');
    return posts[postId] = PinwallPost.fromJson(
        {...posts[postId]!.toJson(), 'pos_x': x, 'pos_y': y});
  }
}

class _Meals implements MealPlanService {
  bool refuse = true;
  var plan = <String, dynamic>{
    'id': 'server-meal-1',
    'group_id': _groupId,
    'date': '2026-10-14',
    'slot': 'dinner',
    'recipe_id': 'server-recipe-1',
    'servings': 2,
    'created_at': '2026-10-01T00:00:00Z',
    'updated_at': '2026-10-01T00:00:00Z',
  };

  @override
  Future<List<dynamic>> listMealPlansRaw(String groupId,
          {required String from, required String to}) async =>
      [plan];

  @override
  Future<MealPlan> updateMealPlanRaw(String id, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    if (refuse) throw _forbidden('/meal-plans/$id');
    plan = {...plan, ...body};
    return MealPlan.fromJson(plan);
  }

  @override
  Future<void> flushMealPlanNotifications(String groupId) async {}

  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('unexpected: ${i.memberName}');
}

class _Money extends FakeFinanceService {
  bool refuse = true;
  var expense = api.Expense(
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
  );

  @override
  Future<List<api.Expense>> listExpenses(String groupId,
          {int limit = 50, int offset = 0}) async =>
      offset == 0 ? [expense] : const [];

  @override
  Future<api.FinanceSummary> getFinanceSummary(String groupId) async =>
      const api.FinanceSummary(balances: [], reimbursements: []);

  @override
  Future<api.Expense> updateExpense(String id, api.UpdateExpenseRequest req,
      {String? idempotencyKey}) async {
    if (refuse) throw _forbidden('/expenses/$id');
    return expense = api.Expense.fromJson({
      ...expense.toJson(),
      if (req.amount != null) 'amount': req.amount,
      if (req.amount != null) 'base_amount': req.amount,
    });
  }
}

void main() {
  late AppDatabase db;

  setUp(() => db = _memoryDb());
  tearDown(() => db.close());

  group('a chore change the server refused', () {
    late _Chores remote;
    late ChoreRepository chores;

    setUp(() async {
      remote = _Chores()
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
            pendingAssignment: _turn(),
            dueStatus: 'later',
            assignedToMe: true,
          ),
        ];
      chores = ChoreRepository(db: db, remote: remote, onLocalWrite: () {});
      await chores.refreshCurrentChores(_groupId);
    });

    Future<ChoreAssignment> shown() async =>
        (await chores.getCurrentChoresOnce(_groupId)).single.pendingAssignment!;

    Future<void> refusedThenRefreshed() async {
      await chores.drainOutboxOnce();
      expect(await db.outboxFailedCount(), 1);
      await chores.refreshCurrentChores(_groupId);
    }

    test('Done shows the turn still open after a refresh, and done after Retry',
        () async {
      await chores.completeOfflineFirst('server-chore-1', groupId: _groupId);
      expect((await shown()).status, 'completed', reason: 'on its way');
      await refusedThenRefreshed();

      expect((await shown()).status, 'pending');

      remote.refuse = false;
      await _retry(db, chores.drainOutboxOnce);
      expect((await shown()).status, 'completed');
    });

    test(
        'Skip shows the turn still open after a refresh, and skipped after '
        'Retry', () async {
      await chores.skipOfflineFirst('server-chore-1', groupId: _groupId);
      await refusedThenRefreshed();

      expect((await shown()).status, 'pending');

      remote.refuse = false;
      await _retry(db, chores.drainOutboxOnce);
      expect((await shown()).status, 'skipped');
    });

    test('Move shows the old day after a refresh, and the new one after Retry',
        () async {
      final moved = DateTime.utc(2026, 12, 20, 9);
      await chores.rescheduleOfflineFirst('server-chore-1', moved,
          groupId: _groupId);
      await refusedThenRefreshed();

      expect((await shown()).dueDate!.toUtc(), DateTime.utc(2026, 12, 14));

      remote.refuse = false;
      await _retry(db, chores.drainOutboxOnce);
      expect((await shown()).dueDate!.toUtc(), moved);
    });
  });

  group('a note change the server refused', () {
    late _Notes remote;
    late PinwallRepository pinwall;
    late String postId;

    setUp(() async {
      remote = _Notes();
      pinwall = PinwallRepository(db: db, remote: remote, onLocalWrite: () {});
      postId = (await remote.createPost(_groupId, content: 'Bring chairs')).id;
      await pinwall.refreshPosts(_groupId);
    });

    Future<PinwallPost> shown() async =>
        (await pinwall.getPostsOnce(_groupId)).single;

    test(
        'an edit shows the server words after a refresh, and the new ones '
        'after Retry', () async {
      await pinwall.updatePostOfflineFirst(_groupId, postId,
          content: 'Bring six chairs', color: '', size: '');
      await pinwall.drainOutboxOnce();
      expect(await db.outboxFailedCount(), 1);
      await pinwall.refreshPosts(_groupId);

      expect((await shown()).content, 'Bring chairs');

      remote.refuse = false;
      await _retry(db, pinwall.drainOutboxOnce);
      expect((await shown()).content, 'Bring six chairs');
    });

    test(
        'a move shows the note where the server has it after a refresh, and '
        'moved after Retry', () async {
      await pinwall.updatePostPositionOfflineFirst(_groupId, postId, 120, 80);
      await pinwall.drainOutboxOnce();
      expect(await db.outboxFailedCount(), 1);
      await pinwall.refreshPosts(_groupId);

      expect((await shown()).posX, isNull);

      remote.refuse = false;
      await _retry(db, pinwall.drainOutboxOnce);
      expect([(await shown()).posX, (await shown()).posY], [120, 80]);
    });
  });

  test(
      'a meal edit the server refused shows the server copy after a refresh, '
      'and the edit after Retry', () async {
    final remote = _Meals();
    final meals = MealPlanRepository(db: db, remote: remote, autoSync: false);
    Future<List<MealPlan>> week() =>
        meals.load(_groupId, from: '2026-10-12', to: '2026-10-18');
    final plan = (await week()).single;

    await meals.updateOfflineFirst(
        plan, const UpdateMealPlanRequest(servings: 4));
    await meals.drainOutboxOnce();
    expect(await db.outboxFailedCount(), 1);

    expect([for (final p in await week()) p.servings], [2]);

    remote.refuse = false;
    await _retry(db, meals.drainOutboxOnce);
    final cached =
        await meals.getCached(_groupId, from: '2026-10-12', to: '2026-10-18');
    expect([for (final p in cached!) p.servings], [4]);
  });

  test(
      'an expense edit the server refused shows the server amount after a '
      'refresh, and the edit after Retry', () async {
    final remote = _Money();
    final money = FinanceRepository(db: db, remote: remote, autoSync: false);
    await money.refreshGroup(_groupId);
    Future<List<int>> amounts() async =>
        [for (final e in await db.getExpensesByGroupOnce(_groupId)) e.amount];

    await money.updateExpenseOfflineFirst(
        'server-expense-1', const api.UpdateExpenseRequest(amount: 4200));
    await money.drainOutboxOnce();
    expect(await db.outboxFailedCount(), 1);
    await money.refreshGroup(_groupId);

    expect(await amounts(), [3000]);

    remote.refuse = false;
    await _retry(db, money.drainOutboxOnce);
    expect(await amounts(), [4200]);
  });
}
