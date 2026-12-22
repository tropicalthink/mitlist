import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/outbox_error_classifier.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/unanswered_server.dart';

// A change made to something whose create failed for good waits with it in
// the sync sheet. Retrying the create must send that change too, not leave
// it failed for good behind a create that has landed.

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

const _groupId = 'group-1';

DioException _serverError(String path) => DioException(
      requestOptions: RequestOptions(path: path),
      response:
          Response(requestOptions: RequestOptions(path: path), statusCode: 500),
      type: DioExceptionType.badResponse,
    );

/// Drains [drain] until the op fails for good, one backoff apart.
Future<void> _failForGood(Future<void> Function() drain) async {
  for (var i = 1; i <= kOutboxMaxAttempts; i++) {
    await withClock(
        Clock.fixed(DateTime.now().add(Duration(minutes: i))), drain);
  }
}

/// Retry on [createType]'s one queued op, as the sync sheet's Retry on that
/// row does, then the follow-up drain the coordinator schedules.
Future<void> _retryCreate(
    AppDatabase db, String createType, Future<void> Function() drain) async {
  final create = (await db.getOutboxOpsByType(createType)).single;
  await db.resetFailedOutboxOps(id: create.id);
  await afterBackoff(drain);
  await afterBackoff(drain);
}

class _Notes extends PinwallServer {
  bool failCreates = true;

  @override
  Future<PinwallPost> createPost(
    String groupId, {
    required String content,
    DateTime? remindAt,
    String? linkedEntityType,
    String? linkedEntityId,
    String? color,
    String? idempotencyKey,
  }) {
    if (failCreates) throw _serverError('/groups/$groupId/pinwall');
    return super.createPost(groupId,
        content: content,
        remindAt: remindAt,
        linkedEntityType: linkedEntityType,
        linkedEntityId: linkedEntityId,
        idempotencyKey: idempotencyKey);
  }
}

class _Meals implements MealPlanService {
  bool failCreates = true;
  final plans = <String, Map<String, dynamic>>{};
  final updated = <String>[];

  MealPlan _plan(String id) => MealPlan.fromJson({
        'id': id,
        'group_id': _groupId,
        ...plans[id]!,
        'created_at': '2026-10-01T00:00:00Z',
        'updated_at': '2026-10-01T00:00:00Z',
      });

  @override
  Future<MealPlan> createMealPlanRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    if (failCreates) throw _serverError('/meal-plans');
    final id = '00000000-0000-0000-0000-00000000000${plans.length + 1}';
    plans[id] = {
      'date': body['date'],
      'slot': body['slot'] ?? 'dinner',
      'recipe_id': body['recipe_id'],
      'servings': body['servings'],
    };
    return _plan(id);
  }

  @override
  Future<MealPlan> updateMealPlanRaw(String id, Map<String, dynamic> patch,
      {String? idempotencyKey}) async {
    if (!plans.containsKey(id)) throw notFound('/meal-plans/$id');
    plans[id]!.addAll(patch);
    updated.add(id);
    return _plan(id);
  }

  @override
  Future<void> flushMealPlanNotifications(String groupId) async {}

  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('unexpected: ${i.memberName}');
}

void main() {
  late AppDatabase db;

  setUp(() => db = _memoryDb());
  tearDown(() => db.close());

  test('retrying a note that failed for good also sends the move made to it',
      () async {
    final notes = _Notes();
    final pinwall = PinwallRepository(db: db, remote: notes);
    final note = await pinwall.createPostOfflineFirst(_groupId,
        content: 'Bring chairs', userId: 'u1');
    await _failForGood(pinwall.drainOutboxOnce);
    await pinwall.updatePostPositionOfflineFirst(_groupId, note, 10, 20);
    await afterBackoff(pinwall.drainOutboxOnce);
    expect(await db.outboxFailedCount(), 2, reason: 'the move waits with it');

    notes.failCreates = false;
    await _retryCreate(db, 'createPinwallPost', pinwall.drainOutboxOnce);

    expect(notes.moves, [notes.posts.keys.single]);
    expect(await db.outboxFailedCount(), 0);
    expect(await db.outboxCount(), 0);
  });

  test('retrying a meal that failed for good also sends the change made to it',
      () async {
    final remote = _Meals();
    final meals = MealPlanRepository(db: db, remote: remote, autoSync: false);
    final plan = await meals.createOfflineFirst(const CreateMealPlanRequest(
      groupId: _groupId,
      date: '2026-10-14',
      entry: RecipeMeal('00000000-0000-0000-0000-0000000000aa'),
      servings: 2,
    ));
    await _failForGood(meals.drainOutboxOnce);
    await meals.updateOfflineFirst(
        plan, const UpdateMealPlanRequest(servings: 4));
    await afterBackoff(meals.drainOutboxOnce);
    expect(await db.outboxFailedCount(), 2, reason: 'the change waits with it');

    remote.failCreates = false;
    await _retryCreate(
        db, MealPlanRepository.createType, meals.drainOutboxOnce);

    expect(remote.updated, [remote.plans.keys.single]);
    expect(remote.plans.values.single['servings'], 4);
    expect(await db.outboxFailedCount(), 0);
    expect(await db.outboxCount(), 0);
  });
}
