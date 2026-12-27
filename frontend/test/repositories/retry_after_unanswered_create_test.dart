import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/outbox_error_classifier.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/services/list_service.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/unanswered_server.dart';

// What the server may hold must survive the outbox's own bookkeeping. A
// Retry re-arms a failed op, but a create whose request went out may still
// have landed; a delete or a rename made before the next drain must follow
// it, not drop it or fold into it. A refusal is the opposite: the server
// holds nothing, keeps the refusal under the key, and a Retry must ask
// again under a fresh one.

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

const _groupId = 'group-1';

/// A list server whose next create lands but whose answer the app cannot
/// read: the op fails for good, though the server holds the list.
class _Lists extends ListServer {
  bool breakNextAnswer = false;

  /// While set, every create is answered with this status and not applied.
  int? failCreatesWith;

  @override
  Future<ItemList> createList(CreateListRequest req,
      {String? idempotencyKey}) async {
    final status = failCreatesWith;
    if (status != null) {
      throw DioException(
        requestOptions: RequestOptions(path: '/lists'),
        response: Response(
            requestOptions: RequestOptions(path: '/lists'), statusCode: status),
        type: DioExceptionType.badResponse,
      );
    }
    final list = await super.createList(req, idempotencyKey: idempotencyKey);
    if (breakNextAnswer) {
      breakNextAnswer = false;
      throw StateError('unreadable answer');
    }
    return list;
  }
}

/// A list server holding items, whose next `POST /lists/ops` runs and then
/// loses its answer.
class _Items extends ListServer {
  final items = <String, ListItem>{};
  bool loseNextBatchAnswer = false;

  @override
  Future<List<ListOpOutcome>> sendListOps(List<ListOp> ops) async {
    final outcomes = await super.sendListOps(ops);
    if (loseNextBatchAnswer) {
      loseNextBatchAnswer = false;
      throw answerLost('/lists/ops');
    }
    return outcomes;
  }

  @override
  Future<ListItem> createItem(String listId, CreateListItemRequest req,
          {String? idempotencyKey}) =>
      server.write('/lists/$listId/items', idempotencyKey, {
        'name': req.name,
        'quantity': req.quantity,
      }, () async {
        final item = await super.createItem(listId, req);
        items[item.id] = item;
        return item;
      });

  @override
  Future<void> deleteItem(String listId, String itemId,
      {String? idempotencyKey}) async {
    await super.deleteItem(listId, itemId, idempotencyKey: idempotencyKey);
    if (items.remove(itemId) == null) {
      throw notFound('/lists/$listId/items/$itemId');
    }
  }
}

/// The meal plan endpoints behind the server's idempotency middleware,
/// which stores every answer under 500, refusals included.
class _Meals implements MealPlanService {
  final recipes = <String>{};
  final created = <Map<String, dynamic>>[];
  final _answers =
      <String, ({String body, MealPlan? plan, DioException? error})>{};

  @override
  Future<MealPlan> createMealPlanRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    final hash = jsonEncode(body);
    final stored = _answers[idempotencyKey];
    if (stored != null) {
      if (stored.body != hash) {
        throw DioException(
          requestOptions: RequestOptions(path: '/meal-plans'),
          response: Response(
            requestOptions: RequestOptions(path: '/meal-plans'),
            statusCode: 409,
          ),
          type: DioExceptionType.badResponse,
        );
      }
      if (stored.error case final error?) throw error;
      return stored.plan!;
    }
    MealPlan? plan;
    DioException? error;
    if (recipes.contains(body['recipe_id'])) {
      created.add(body);
      plan = MealPlan.fromJson({
        'id': '00000000-0000-0000-0000-00000000000${created.length}',
        'group_id': _groupId,
        'date': body['date'],
        'slot': body['slot'] ?? 'dinner',
        'recipe_id': body['recipe_id'],
        'servings': body['servings'],
        'created_at': '2026-10-01T00:00:00Z',
        'updated_at': '2026-10-01T00:00:00Z',
      });
    } else {
      error = notFound('/meal-plans');
    }
    if (idempotencyKey != null) {
      _answers[idempotencyKey] = (body: hash, plan: plan, error: error);
    }
    if (error != null) throw error;
    return plan!;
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

  group('after Retry', () {
    late _Lists remote;
    late ListRepository repo;

    setUp(() {
      remote = _Lists();
      repo = ListRepository(db: db, remote: remote, autoSync: false);
    });
    tearDown(() => repo.dispose());

    Future<ItemList> listCreatedButFailed() async {
      final local = await repo.createListOfflineFirst(
          const CreateListRequest(groupId: _groupId, name: 'Weekend'));
      remote.breakNextAnswer = true;
      await repo.drainOutboxOnce();
      expect(remote.lists, hasLength(1));
      expect(await db.outboxFailedCount(), 1);
      // Retry, as the sync sheet's button does, before the next drain.
      await db.resetFailedOutboxOps();
      return local;
    }

    test('a list deleted before the retried create goes out is not kept',
        () async {
      final local = await listCreatedButFailed();

      await repo.deleteListOfflineFirst(local.id);
      await afterBackoff(repo.drainOutboxOnce);

      expect(remote.lists, isEmpty);
      expect(await db.outboxCount(), 0);
    });

    test('a list renamed before the retried create goes out syncs the name',
        () async {
      final local = await listCreatedButFailed();

      await repo.updateListOfflineFirst(
          local.id, const UpdateListRequest(name: 'Party'));
      await afterBackoff(repo.drainOutboxOnce);

      expect(remote.lists.values.single.name, 'Party');
      expect(await db.outboxCount(), 0);
    });
  });

  test(
      'a meal refused under its key, then pointed at the synced recipe, goes '
      'through on Retry', () async {
    final remote = _Meals();
    final meals = MealPlanRepository(db: db, remote: remote, autoSync: false);
    // Before 15b83020 a meal with a recipe made offline went out first,
    // naming the recipe's temp id: the server refused it with a 404, keeps
    // that answer under the meal's key, and the app kept the meal as a change
    // that failed. (Today a 404 says the recipe is gone, and its dinner goes
    // with it; so what such a phone still holds is written down by hand.)
    await meals.createOfflineFirst(const CreateMealPlanRequest(
      groupId: _groupId,
      date: '2026-10-14',
      entry: RecipeMeal('local-recipe-1'),
      servings: 2,
    ));
    final op =
        (await db.getOutboxOpsByType(MealPlanRepository.createType)).single;
    await expectLater(
        remote.createMealPlanRaw(
            ((jsonDecode(op.payloadJson) as Map)['request'] as Map).cast(),
            idempotencyKey: op.idempotencyKey),
        throwsA(isA<DioException>()));
    await db.markOutboxRefused(op.id,
        error: 'not found', idempotencyKey: '${op.idempotencyKey}:again');
    expect(await db.outboxFailedCount(), 1);

    // The recipe's create lands and points queued ops at its server id.
    remote.recipes.add('server-recipe-1');
    await db.rewriteOutboxPayloadIds(
        oldId: 'local-recipe-1', newId: 'server-recipe-1');

    await db.resetFailedOutboxOps();
    await meals.drainOutboxOnce();

    expect(remote.created.single['recipe_id'], 'server-recipe-1');
    expect(await db.outboxCount(), 0);
  });

  group('list items', () {
    late _Items remote;
    late ListRepository repo;
    late String listId;

    setUp(() async {
      remote = _Items();
      repo = ListRepository(db: db, remote: remote, autoSync: false);
      final local = await repo.createListOfflineFirst(
          const CreateListRequest(groupId: _groupId, name: 'Groceries'));
      await repo.drainOutboxOnce();
      listId = repo.resolveListId(local.id);
    });
    tearDown(() => repo.dispose());

    test(
        'an item deleted after its create went out unanswered with another '
        'is not kept', () async {
      await repo.createItemOfflineFirst(
          listId, const CreateListItemRequest(name: 'Milk'));
      final bread = await repo.createItemOfflineFirst(
          listId, const CreateListItemRequest(name: 'Bread'));
      remote.loseNextBatchAnswer = true;
      await repo.drainOutboxOnce();
      expect(remote.items, hasLength(2));

      await repo.deleteItemOfflineFirst(listId, bread.id);
      await afterBackoff(repo.drainOutboxOnce);

      expect(remote.items.values.map((i) => i.name), ['Milk']);
      expect(await db.outboxCount(), 0);
    });

    test('an item whose create was refused is deleted without a request',
        () async {
      remote.throwOnCreateItem = DioException(
        requestOptions: RequestOptions(path: '/lists/$listId/items'),
        response: Response(
          requestOptions: RequestOptions(path: '/lists/$listId/items'),
          statusCode: 400,
        ),
        type: DioExceptionType.badResponse,
      );
      final milk = await repo.createItemOfflineFirst(
          listId, const CreateListItemRequest(name: 'Milk'));
      await repo.drainOutboxOnce();
      expect(await db.outboxFailedCount(), 1);

      await repo.deleteItemOfflineFirst(listId, milk.id);
      await repo.drainOutboxOnce();

      expect(remote.deleteItemCalls, isEmpty);
      expect(await db.outboxCount(), 0);
    });

    test('an item added and taken back before it went out sends nothing',
        () async {
      final milk = await repo.createItemOfflineFirst(
          listId, const CreateListItemRequest(name: 'Milk'));

      await repo.deleteItemOfflineFirst(listId, milk.id);
      await repo.drainOutboxOnce();

      expect(remote.createItemCalls, isEmpty);
      expect(await db.outboxCount(), 0);
    });
  });

  test(
      'an item added to a list that failed for good, then deleted, never '
      'reaches the server', () async {
    final lists = _Lists()..failCreatesWith = 400;
    final listRepo = ListRepository(db: db, remote: lists, autoSync: false);
    addTearDown(listRepo.dispose);
    final list = await listRepo.createListOfflineFirst(
        const CreateListRequest(groupId: _groupId, name: 'Party'));
    final milk = await listRepo.createItemOfflineFirst(
        list.id, const CreateListItemRequest(name: 'Milk'));
    await listRepo.drainOutboxOnce();
    expect(await db.outboxFailedCount(), 1);

    await listRepo.deleteItemOfflineFirst(list.id, milk.id);
    lists.failCreatesWith = null;
    await db.resetFailedOutboxOps();
    await afterBackoff(listRepo.drainOutboxOnce);

    expect(lists.lists, hasLength(1));
    expect(lists.createItemCalls, isEmpty);
    expect(lists.deleteItemCalls, isEmpty);
    expect(await db.outboxCount(), 0);
  });

  test(
      'a note parked behind a list that failed for good is deleted without '
      'a request', () async {
    final lists = _Lists()..failCreatesWith = 500;
    final listRepo = ListRepository(db: db, remote: lists, autoSync: false);
    addTearDown(listRepo.dispose);
    final notes = PinwallServer();
    final pinwall = PinwallRepository(
      db: db,
      remote: notes,
      resolveLinkedId: (type, id) async => listRepo.resolveListId(id),
    );
    final list = await listRepo.createListOfflineFirst(
        const CreateListRequest(groupId: _groupId, name: 'Party'));
    for (var i = 1; i <= kOutboxMaxAttempts; i++) {
      await withClock(Clock.fixed(DateTime.now().add(Duration(minutes: i))),
          listRepo.drainOutboxOnce);
    }
    expect(await db.outboxFailedCount(), 1);
    final note = await pinwall.createPostOfflineFirst(_groupId,
        content: 'Bring chairs',
        userId: 'u1',
        linkedEntityType: 'list',
        linkedEntityId: list.id);
    await pinwall.drainOutboxOnce();

    await pinwall.deletePostOfflineFirst(_groupId, note);
    await afterBackoff(pinwall.drainOutboxOnce);

    expect(notes.posts, isEmpty);
    expect(
        (await db.select(db.outboxOps).get())
            .where((op) => op.type.contains('Pinwall')),
        isEmpty);
  });
}
