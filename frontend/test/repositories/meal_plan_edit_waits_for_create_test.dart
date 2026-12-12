import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/unanswered_server.dart';

// A meal planned offline is known to the server only once its create lands.
// An edit or removal sent before goes out under its local id, which the
// server refuses (400, backend meal_plan.go parseUUIDParam): the removal is
// dead-lettered and the meal is created anyway. An edit naming a recipe made
// offline is answered 404 by the server, which the app read as "a housemate
// removed the meal" and dropped both the edit and the meal.

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

const _groupId = 'g1';
const _firstMealId = '00000000-0000-0000-0000-000000000000';

DioException _answer(String path, int status) => DioException(
      requestOptions: RequestOptions(path: path),
      response: Response(
          requestOptions: RequestOptions(path: path), statusCode: status),
      type: DioExceptionType.badResponse,
    );

/// The meal plan endpoints as the server answers them: an id that is not a
/// UUID is a 400, an unknown meal or recipe a 404.
class _Meals implements MealPlanService {
  _Meals(this.recipes);

  final RecipeServer recipes;
  final meals = <String, Map<String, dynamic>>{};
  final requests = <String>[];
  var _next = 0;

  MealPlan _plan(String id) => MealPlan.fromJson({
        'id': id,
        'group_id': _groupId,
        'created_at': '2026-10-01T00:00:00Z',
        'updated_at': '2026-10-01T00:00:00Z',
        ...meals[id]!,
      });

  @override
  Future<MealPlan> createMealPlanRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    requests.add('create');
    if (!recipes.recipes.containsKey(body['recipe_id'])) {
      throw notFound('/meal-plans');
    }
    final id = '00000000-0000-0000-0000-00000000000${_next++}';
    meals[id] = {
      'date': body['date'],
      'slot': body['slot'] ?? 'dinner',
      'recipe_id': body['recipe_id'],
      'servings': body['servings'],
    };
    return _plan(id);
  }

  @override
  Future<MealPlan> updateMealPlanRaw(String id, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    requests.add('update $id');
    if (id.startsWith('local-')) throw _answer('/meal-plans/$id', 400);
    final meal = meals[id];
    final recipeId = body['recipe_id'];
    if (meal == null ||
        (recipeId != null && !recipes.recipes.containsKey(recipeId))) {
      throw notFound('/meal-plans/$id');
    }
    meal.addAll(body);
    return _plan(id);
  }

  @override
  Future<void> deleteMealPlanRaw(String id, {String? idempotencyKey}) async {
    requests.add('delete $id');
    if (id.startsWith('local-')) throw _answer('/meal-plans/$id', 400);
    if (meals.remove(id) == null) throw notFound('/meal-plans/$id');
  }

  @override
  Future<void> flushMealPlanNotifications(String groupId) async {}

  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('unexpected: ${i.memberName}');
}

void main() {
  late AppDatabase db;
  late RecipeServer recipeServer;
  late _Meals mealServer;
  late RecipeRepository recipes;
  late MealPlanRepository meals;

  setUp(() {
    db = _memoryDb();
    recipeServer = RecipeServer();
    mealServer = _Meals(recipeServer);
    recipes = RecipeRepository(db: db, remote: recipeServer, autoSync: false);
    meals = MealPlanRepository(db: db, remote: mealServer, autoSync: false);
  });

  tearDown(() => db.close());

  Future<void> drain() async {
    await recipes.drainOutboxOnce();
    await meals.drainOutboxOnce();
  }

  /// The recipe server refuses the first round, as a 500 would.
  Future<void> drainTwiceWithRecipesDownFirst() async {
    recipeServer.refuseCreatesWith = 500;
    await drain();
    recipeServer.refuseCreatesWith = null;
    await afterBackoff(drain);
  }

  Future<Recipe> offlineRecipe(String title) =>
      recipes.createRecipeOfflineFirst(CreateRecipeRequest(title: title));

  Future<MealPlan> planMeal(String recipeId) =>
      meals.createOfflineFirst(CreateMealPlanRequest(
        groupId: _groupId,
        date: '2026-10-14',
        entry: RecipeMeal(recipeId),
        servings: 2,
      ));

  test(
      'a meal removed before its create went out is created and then '
      'removed, never asked for under its local id', () async {
    final stew = await offlineRecipe('Stew');
    final meal = await planMeal(stew.id);
    await meals.deleteOfflineFirst(meal);

    await drainTwiceWithRecipesDownFirst();

    expect(mealServer.requests, ['create', 'delete $_firstMealId']);
    expect(mealServer.meals, isEmpty);
    expect(await db.outboxCount(), 0);
    expect(await db.outboxFailedCount(), 0);
  });

  test('an edit to a meal whose create has not gone out follows the create',
      () async {
    final stew = await offlineRecipe('Stew');
    final meal = await planMeal(stew.id);
    await meals.updateOfflineFirst(
        meal, const UpdateMealPlanRequest(servings: 4));

    await drainTwiceWithRecipesDownFirst();

    expect(mealServer.requests, ['create', 'update $_firstMealId']);
    expect(mealServer.meals.values.single['servings'], 4);
    expect(await db.outboxCount(), 0);
    expect(await db.outboxFailedCount(), 0);
  });

  test(
      'an edit to a recipe made offline waits for that recipe and keeps '
      'the meal', () async {
    final curry = await offlineRecipe('Curry');
    final meal = await planMeal(curry.id);
    await drain();

    final soup = await offlineRecipe('Soup');
    await meals.updateOfflineFirst(
        meal, UpdateMealPlanRequest(recipeId: soup.id));
    await drainTwiceWithRecipesDownFirst();

    final soupId = recipeServer.recipes.entries
        .singleWhere((e) => e.value.title == 'Soup')
        .key;
    expect(mealServer.requests, ['create', 'update $_firstMealId']);
    expect(mealServer.meals.values.single['recipe_id'], soupId);
    expect(await db.outboxCount(), 0);
    expect(await db.outboxFailedCount(), 0);
  });
}
