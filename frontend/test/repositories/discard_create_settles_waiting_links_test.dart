import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/outbox_error_classifier.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/services/outbox_coordinator.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fakes.dart';
import '../support/unanswered_server.dart';

// Something that names another thing made offline (a meal its recipe, a note
// the list it links to) waits for that thing's create, and fails for good
// with it. Discarding that create in the sync sheet must settle what waits on
// it too: nothing may stay queued naming an id the server will never know.
// A meal is its recipe on a day, so it goes with the recipe. A note is the
// person's own words, so it stays and goes out without the link.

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

class _Recipes extends RecipeServer {
  @override
  Future<Recipe> createRecipeRaw(Map<String, dynamic> body,
          {String? idempotencyKey}) =>
      throw _serverError('/recipes');
}

class _Lists extends ListServer {
  @override
  Future<ItemList> createList(CreateListRequest req,
          {String? idempotencyKey}) =>
      throw _serverError('/lists');
}

class _Meals implements MealPlanService {
  final plans = <Map<String, dynamic>>[];

  @override
  Future<MealPlan> createMealPlanRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    plans.add(body);
    return MealPlan.fromJson({
      'id': 'server-meal-1',
      'group_id': _groupId,
      ...body,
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

class _FailingMeals implements MealPlanService {
  @override
  Future<MealPlan> createMealPlanRaw(Map<String, dynamic> body,
          {String? idempotencyKey}) =>
      throw _serverError('/meal-plans');

  @override
  Future<void> flushMealPlanNotifications(String groupId) async {}

  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('unexpected: ${i.memberName}');
}

class _Cooks extends RecipeServer {
  final cooks = <Map<String, dynamic>>[];

  @override
  Future<RecipeCook> recordCookRaw(String recipeId, Map<String, dynamic> cook,
      {String? idempotencyKey}) async {
    cooks.add(cook);
    return RecipeCook.fromJson({...cook, 'recipe_id': recipeId});
  }
}

/// Recipes and their cooks: a cook of a recipe it does not have is refused.
class _Kitchen extends RecipeServer {
  final cooks = <(String recipe, Object? cook)>[];

  @override
  Future<RecipeCook> recordCookRaw(String recipeId, Map<String, dynamic> cook,
      {String? idempotencyKey}) async {
    if (!recipes.containsKey(recipeId)) {
      final path = '/recipes/$recipeId/cooks';
      throw DioException(
        requestOptions: RequestOptions(path: path),
        response: Response(
          requestOptions: RequestOptions(path: path),
          statusCode: 404,
          data: const {'error': 'not_found'},
        ),
        type: DioExceptionType.badResponse,
      );
    }
    cooks.add((recipeId, cook['id']));
    return RecipeCook.fromJson({...cook, 'recipe_id': recipeId});
  }
}

void main() {
  late AppDatabase db;
  late FakeConnectivityService connectivity;

  setUp(() {
    db = _memoryDb();
    connectivity = FakeConnectivityService();
  });
  tearDown(() async {
    connectivity.dispose();
    await db.close();
  });

  OutboxCoordinator coordinator({
    ListRepository? lists,
    RecipeRepository? recipes,
    PinwallRepository? pinwall,
    MealPlanRepository? meals,
  }) {
    final sync = OutboxCoordinator(
      db: db,
      connectivity: connectivity,
      listRepo: lists ??
          ListRepository(db: db, remote: ListServer(), autoSync: false),
      financeRepo: FinanceRepository(db: db, remote: FakeFinanceService()),
      recipeRepo: recipes ?? RecipeRepository(db: db, remote: RecipeServer()),
      choreRepo: ChoreRepository(db: db, remote: FakeChoreService()),
      pinwallRepo:
          pinwall ?? PinwallRepository(db: db, remote: PinwallServer()),
      mealPlanRepo: meals,
    );
    addTearDown(sync.dispose);
    return sync;
  }

  Future<String> failedCreate(String type) async =>
      (await db.getOutboxOpsByType(type)).single.id;

  test(
      'discarding a recipe that failed for good drops the meal planned with '
      'it', () async {
    final recipes =
        RecipeRepository(db: db, remote: _Recipes(), autoSync: false);
    final mealServer = _Meals();
    final meals =
        MealPlanRepository(db: db, remote: mealServer, autoSync: false);
    final sync = coordinator(recipes: recipes, meals: meals);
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
    expect(await db.outboxFailedCount(), 2, reason: 'the meal waits with it');

    await sync.discardFailedOp(await failedCreate('createRecipe'));

    expect(await db.outboxCount(), 0);
    expect(await MealPlanRepository.pendingChanges(db), isEmpty,
        reason: 'the meal is off the plan');
    await db.resetFailedOutboxOps();
    await afterBackoff(meals.drainOutboxOnce);
    expect(mealServer.plans, isEmpty,
        reason: 'nothing goes out naming a recipe the server never had');
  });

  // The server has not taken the recipe (yet): a cook of it sent now would
  // name an id only this device knows, be answered "not found" and be
  // dropped as the cook of a deleted recipe.
  test(
      'a cook of a recipe the server would not take waits with it, and '
      'follows it on Retry', () async {
    final kitchen = _Kitchen()..refuseCreatesWith = 500;
    final recipes = RecipeRepository(db: db, remote: kitchen, autoSync: false);
    final sync = coordinator(recipes: recipes);
    final recipe = await recipes
        .createRecipeOfflineFirst(const CreateRecipeRequest(title: 'Stew'));
    await _failForGood(recipes.drainOutboxOnce);
    final cook = await recipes.recordCookOfflineFirst(
        groupId: _groupId, recipeId: recipe.id);
    await afterBackoff(recipes.drainOutboxOnce);

    expect(await db.getOutboxOpsByType('recordRecipeCook'), hasLength(1),
        reason: 'the cook waits for its recipe');
    expect(await db.outboxFailedCount(), 2, reason: 'and shows with it');

    kitchen.refuseCreatesWith = null;
    await sync.retryOp(await failedCreate('createRecipe'));
    await afterBackoff(recipes.drainOutboxOnce);
    await afterBackoff(recipes.drainOutboxOnce);

    expect(kitchen.cooks, [('server-recipe-1', cook.id)]);
    expect(await db.outboxCount(), 0);
  });

  // The person did cook the recipe: a meal that never reached the server
  // takes the link with it, not the cook.
  test(
      'discarding a meal that failed for good sends the cook of it without '
      'the meal', () async {
    final cookServer = _Cooks();
    final recipes =
        RecipeRepository(db: db, remote: cookServer, autoSync: false);
    final meals =
        MealPlanRepository(db: db, remote: _FailingMeals(), autoSync: false);
    final sync = coordinator(recipes: recipes, meals: meals);
    const recipeId = '44444444-4444-4444-4444-444444444444';
    final meal = await meals.createOfflineFirst(CreateMealPlanRequest(
      groupId: _groupId,
      date: '2026-10-14',
      entry: const RecipeMeal(recipeId),
      servings: 2,
    ));
    await _failForGood(meals.drainOutboxOnce);
    final cook = await recipes.recordCookOfflineFirst(
        groupId: _groupId, recipeId: recipeId, mealPlanId: meal.id);
    await afterBackoff(recipes.drainOutboxOnce);

    await sync.discardFailedOp(await failedCreate('createMealPlan'));

    await afterBackoff(recipes.drainOutboxOnce);
    expect(cookServer.cooks.map((c) => (c['id'], c['meal_plan_id'])),
        [(cook.id, null)]);
    expect(await db.outboxCount(), 0);
  });

  test(
      'discarding a list that failed for good sends the note linked to it '
      'without the link', () async {
    final lists = ListRepository(db: db, remote: _Lists(), autoSync: false);
    addTearDown(lists.dispose);
    final notes = PinwallServer();
    final pinwall = PinwallRepository(db: db, remote: notes);
    final sync = coordinator(lists: lists, pinwall: pinwall);
    final list = await lists.createListOfflineFirst(
        const CreateListRequest(groupId: _groupId, name: 'Weekend'));
    await _failForGood(lists.drainOutboxOnce);
    await pinwall.createPostOfflineFirst(_groupId,
        content: 'For Saturday',
        userId: 'u1',
        linkedEntityType: 'list',
        linkedEntityId: list.id);
    await afterBackoff(pinwall.drainOutboxOnce);
    expect(await db.outboxFailedCount(), 2, reason: 'the note waits with it');

    await sync.discardFailedOp(await failedCreate('createList'));

    expect(await db.outboxFailedCount(), 0);
    final shown = (await pinwall.getPostsOnce(_groupId)).single;
    expect([shown.content, shown.linkedEntityId], ['For Saturday', null]);

    await afterBackoff(pinwall.drainOutboxOnce);
    final sent = notes.posts.values.single;
    expect([sent.content, sent.linkedEntityType, sent.linkedEntityId],
        ['For Saturday', null, null]);
    expect(await db.outboxCount(), 0);
  });

  // Three changes show as failed: the list, the note about it, the note's
  // edit. Whichever the person drops first, the note is theirs and goes
  // out; dropped with the list alone, so does its edit.
  for (final editFirst in [false, true]) {
    test(
        'a note about a list that failed for good goes out when the list is '
        'discarded${editFirst ? ' after the note\'s edit' : ', with its edit'}',
        () async {
      final lists = ListRepository(db: db, remote: _Lists(), autoSync: false);
      addTearDown(lists.dispose);
      final notes = PinwallServer();
      final pinwall = PinwallRepository(db: db, remote: notes);
      final sync = coordinator(lists: lists, pinwall: pinwall);
      final list = await lists.createListOfflineFirst(
          const CreateListRequest(groupId: _groupId, name: 'Weekend'));
      await _failForGood(lists.drainOutboxOnce);
      final noteId = await pinwall.createPostOfflineFirst(_groupId,
          content: 'For Saturday',
          userId: 'u1',
          linkedEntityType: 'list',
          linkedEntityId: list.id);
      await pinwall.updatePostOfflineFirst(_groupId, noteId,
          content: 'For Sunday', color: '', size: '');
      await afterBackoff(pinwall.drainOutboxOnce);
      expect(await db.outboxFailedCount(), 3, reason: 'both wait with it');

      if (editFirst) {
        await sync.discardFailedOp(await failedCreate('updatePinwallPost'));
      }
      await sync.discardFailedOp(await failedCreate('createList'));
      await afterBackoff(pinwall.drainOutboxOnce);
      await afterBackoff(pinwall.drainOutboxOnce);

      expect(notes.posts.values.map((p) => p.content), ['For Saturday']);
      expect(notes.updates, editFirst ? isEmpty : [notes.posts.keys.single]);
      expect(await db.outboxCount(), 0);
      expect((await pinwall.getPostsOnce(_groupId)).map((p) => p.id),
          [notes.posts.keys.single]);
    });
  }

  test(
      'dropping the change that was to say what a line is for takes that off '
      'the line', () async {
    const meal = '11111111-1111-4111-8111-111111111111';
    final server = FakeListService();
    final lists = ListRepository(db: db, remote: server, autoSync: false);
    addTearDown(lists.dispose);
    await db.upsertListsRows([
      ListsTableCompanion(
        id: const drift.Value('list-1'),
        groupId: const drift.Value(_groupId),
        name: const drift.Value('Groceries'),
        type: const drift.Value('shopping'),
        createdAt: drift.Value(DateTime.utc(2026)),
        updatedAt: drift.Value(DateTime.utc(2026)),
      ),
    ]);
    // The line went out before its dinner had synced, so without the link.
    await lists.createItemOfflineFirst('list-1',
        const CreateListItemRequest(name: 'Basil', forMealPlanId: meal));
    await lists.drainOutboxOnce();
    final line = (await db.getItemsByListOnce('list-1')).single;
    expect(line.forMealPlanId, meal);
    expect(server.createItemCalls.single.req.forMealPlanId, isNull);
    // The edit that followed with it was refused (the person had just been
    // removed from the household), and they drop it.
    await db.enqueueOutbox(
      id: 'tell-link',
      type: 'updateItem',
      payload: {
        'listId': 'list-1',
        'itemId': line.id,
        'patch': {'for_meal_plan_id': meal},
      },
      idempotencyKey: 'updateItem:${line.id}:link:$meal',
      entityType: 'listItem',
      entityId: line.id,
    );
    server.itemsToReturn = [
      ListItem(
        id: line.id,
        listId: 'list-1',
        name: 'Basil',
        quantity: 1,
        unit: '',
        checked: false,
        position: 0,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    ];

    await coordinator(lists: lists).discardFailedOp('tell-link');

    final after = (await db.getItemsByListOnce('list-1')).single;
    expect([after.name, after.forMealPlanId], ['Basil', null],
        reason: 'the server never heard what it was for');
    expect(await db.outboxCount(), 0);
  });
}
