import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/outbox_error_classifier.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/unanswered_server.dart';

// Something that names another thing made offline (a meal its recipe, a note
// the list it links to) waits for that thing's create. When that create
// failed for good, it waits with it in the sync sheet. Retrying that create
// alone must send it too once the create lands, not leave it failed for good
// behind a create the server has.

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
/// row does, then the drain that sends it.
Future<void> _retryCreate(
    AppDatabase db, String createType, Future<void> Function() drain) async {
  final create = (await db.getOutboxOpsByType(createType)).single;
  await db.resetFailedOutboxOps(id: create.id);
  await afterBackoff(drain);
}

class _Recipes extends RecipeServer {
  bool failCreates = true;

  @override
  Future<Recipe> createRecipeRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) {
    if (failCreates) throw _serverError('/recipes');
    return super.createRecipeRaw(body, idempotencyKey: idempotencyKey);
  }
}

class _Lists extends ListServer {
  bool failCreates = true;

  @override
  Future<ItemList> createList(CreateListRequest req, {String? idempotencyKey}) {
    if (failCreates) throw _serverError('/lists');
    return super.createList(req, idempotencyKey: idempotencyKey);
  }
}

class _Meals implements MealPlanService {
  final plans = <String, Map<String, dynamic>>{};

  @override
  Future<MealPlan> createMealPlanRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    final id = '00000000-0000-0000-0000-00000000000${plans.length + 1}';
    plans[id] = {
      'date': body['date'],
      'slot': body['slot'] ?? 'dinner',
      'recipe_id': body['recipe_id'],
      'servings': body['servings'],
    };
    return MealPlan.fromJson({
      'id': id,
      'group_id': _groupId,
      ...plans[id]!,
      'created_at': '2026-10-01T00:00:00Z',
      'updated_at': '2026-10-01T00:00:00Z',
    });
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

  test(
      'retrying a recipe that failed for good also sends the meal planned '
      'with it', () async {
    final recipeServer = _Recipes();
    final recipes =
        RecipeRepository(db: db, remote: recipeServer, autoSync: false);
    final mealServer = _Meals();
    final meals =
        MealPlanRepository(db: db, remote: mealServer, autoSync: false);
    final recipe = await recipes
        .createRecipeOfflineFirst(const CreateRecipeRequest(title: 'Stew'));
    await _failForGood(recipes.drainOutboxOnce);
    await meals.createOfflineFirst(CreateMealPlanRequest(
      groupId: _groupId,
      date: '2026-10-14',
      entry: RecipeMeal(recipe.id),
      servings: 2,
    ));
    await afterBackoff(meals.drainOutboxOnce);
    expect(mealServer.plans, isEmpty);
    expect(await db.outboxFailedCount(), 2, reason: 'the meal waits with it');

    recipeServer.failCreates = false;
    await _retryCreate(db, 'createRecipe', recipes.drainOutboxOnce);
    await afterBackoff(meals.drainOutboxOnce);

    expect(mealServer.plans.values.single['recipe_id'],
        recipeServer.recipes.keys.single);
    expect(await db.outboxFailedCount(), 0);
    expect(await db.outboxCount(), 0);
  });

  test(
      'retrying a list that failed for good also sends the note linked to '
      'it', () async {
    final listServer = _Lists();
    final lists = ListRepository(db: db, remote: listServer, autoSync: false);
    addTearDown(lists.dispose);
    final notes = PinwallServer();
    final pinwall = PinwallRepository(db: db, remote: notes);
    final list = await lists.createListOfflineFirst(
        const CreateListRequest(groupId: _groupId, name: 'Weekend'));
    await _failForGood(lists.drainOutboxOnce);
    await pinwall.createPostOfflineFirst(_groupId,
        content: 'For Saturday',
        userId: 'u1',
        linkedEntityType: 'list',
        linkedEntityId: list.id);
    await afterBackoff(pinwall.drainOutboxOnce);
    expect(notes.posts, isEmpty);
    expect(await db.outboxFailedCount(), 2, reason: 'the note waits with it');

    listServer.failCreates = false;
    await _retryCreate(db, 'createList', lists.drainOutboxOnce);
    await afterBackoff(pinwall.drainOutboxOnce);

    expect(
        notes.posts.values.single.linkedEntityId, listServer.lists.keys.single);
    expect(await db.outboxFailedCount(), 0);
    expect(await db.outboxCount(), 0);
  });
}
