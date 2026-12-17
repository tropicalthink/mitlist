import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';

// "Cooked" on a meal planned on this device, or cook mode opened from it,
// names the meal by the id the planner shows: its local id until the planner
// reloads, even once the meal's create has synced. The server reads
// meal_plan_id as a UUID and refuses "local-…" (400, recordCookRequest), so
// the cook was dead-lettered and never counted.

AppDatabase _memoryDb() =>
    AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));

const _groupId = '11111111-1111-1111-1111-111111111111';
const _recipeId = '22222222-2222-2222-2222-222222222222';
final _uuidPattern = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-'
    r'[0-9a-f]{4}-[0-9a-f]{12}$');

DioException _badRequest(String path) => DioException(
    requestOptions: RequestOptions(path: path),
    response: Response(
        requestOptions: RequestOptions(path: path),
        statusCode: 400,
        data: {'error': 'invalid request body'}),
    type: DioExceptionType.badResponse);

/// The cooks endpoint as the server decodes it: a meal_plan_id that is not a
/// UUID fails the body (400).
class _Recipes implements RecipeService {
  final cooks = <String, Map<String, dynamic>>{};

  @override
  Future<RecipeCook> recordCookRaw(
    String recipeId,
    Map<String, dynamic> cook, {
    String? idempotencyKey,
  }) async {
    final meal = cook['meal_plan_id'];
    if (meal != null && (meal is! String || !_uuidPattern.hasMatch(meal))) {
      throw _badRequest('/recipes/$recipeId/cooks');
    }
    cooks[cook['id'] as String] = cook;
    return RecipeCook.fromJson({...cook, 'recipe_id': recipeId});
  }

  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('unexpected: ${i.memberName}');
}

class _Meals implements MealPlanService {
  var _next = 0;

  @override
  Future<MealPlan> createMealPlanRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    final id = '33333333-3333-3333-3333-33333333333${_next++}';
    return MealPlan.fromJson({
      'id': id,
      'created_at': '2026-12-01T00:00:00Z',
      'updated_at': '2026-12-01T00:00:00Z',
      ...body,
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
  late _Recipes recipeServer;
  late RecipeRepository recipes;
  late MealPlanRepository meals;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = _memoryDb();
    recipeServer = _Recipes();
    recipes = RecipeRepository(db: db, remote: recipeServer, autoSync: false);
    meals = MealPlanRepository(db: db, remote: _Meals(), autoSync: false);
  });

  tearDown(() => db.close());

  Future<MealPlan> planTonight() =>
      meals.createOfflineFirst(const CreateMealPlanRequest(
        groupId: _groupId,
        date: '2026-12-17',
        entry: RecipeMeal(_recipeId),
        servings: 2,
      ));

  test('a cook of a meal whose create already synced names the server meal',
      () async {
    final meal = await planTonight();
    await meals.drainOutboxOnce(); // leaving the planner flushed it
    final serverMealId = MealPlanRepository.resolveId(meal.id);
    expect(serverMealId, isNot(meal.id));

    // Cook mode was opened from the planner, which still shows the local id.
    await recipes.recordCookOfflineFirst(
        groupId: _groupId, recipeId: _recipeId, mealPlanId: meal.id);
    await recipes.drainOutboxOnce();

    expect(await db.outboxFailedCount(), 0);
    expect(await db.outboxCount(), 0);
    expect(recipeServer.cooks.values.single['meal_plan_id'], serverMealId);
  });

  test('a cook of a meal planned offline goes out after the meal', () async {
    final meal = await planTonight();
    await recipes.recordCookOfflineFirst(
        groupId: _groupId, recipeId: _recipeId, mealPlanId: meal.id);

    // The coordinator drains recipes before meal plans.
    await recipes.drainOutboxOnce();
    expect(await db.outboxFailedCount(), 0);
    expect(recipeServer.cooks, isEmpty);

    await meals.drainOutboxOnce();
    await recipes.drainOutboxOnce();

    expect(await db.outboxFailedCount(), 0);
    expect(await db.outboxCount(), 0);
    expect(recipeServer.cooks.values.single['meal_plan_id'],
        MealPlanRepository.resolveId(meal.id));
  });
}
