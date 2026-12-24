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

// A meal planned with a recipe made offline names the recipe's temp id. The
// meal's create must not go out before the recipe's: the server answers an
// unknown recipe with a 404, stores that answer under the meal's key, and
// the meal is refused for good.

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

const _groupId = 'g1';

/// The meal plan endpoints; a meal naming a recipe [recipes] does not hold
/// is answered 404.
class _Meals implements MealPlanService {
  _Meals(this.recipes);

  final RecipeServer recipes;
  final creates = <Map<String, dynamic>>[];
  var _next = 0;

  @override
  Future<MealPlan> createMealPlanRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    if (!recipes.recipes.containsKey(body['recipe_id'])) {
      throw notFound('/meal-plans');
    }
    creates.add(body);
    return MealPlan.fromJson({
      'id': '00000000-0000-0000-0000-00000000000${_next++}',
      'group_id': _groupId,
      'date': body['date'],
      'slot': body['slot'] ?? 'dinner',
      'recipe_id': body['recipe_id'],
      'servings': body['servings'],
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

  test(
      'a meal with a recipe made offline waits while that recipe has not '
      'synced, then goes out with its server id', () async {
    final stew = await recipes
        .createRecipeOfflineFirst(const CreateRecipeRequest(title: 'Stew'));
    await meals.createOfflineFirst(CreateMealPlanRequest(
      groupId: _groupId,
      date: '2026-10-14',
      entry: RecipeMeal(stew.id),
      servings: 2,
    ));
    recipeServer.refuseCreatesWith = 500;

    await recipes.drainOutboxOnce();
    await meals.drainOutboxOnce();

    expect(mealServer.creates, isEmpty);
    expect(await db.outboxFailedCount(), 0);

    recipeServer.refuseCreatesWith = null;
    await afterBackoff(() async {
      await recipes.drainOutboxOnce();
      await meals.drainOutboxOnce();
    });

    expect(mealServer.creates.single['recipe_id'],
        recipeServer.recipes.keys.single);
    expect(await db.outboxCount(), 0);
  });

  // The recipe's page stays open while it syncs, and still calls it by the id
  // it was made with.
  test('a recipe planned from its page after it synced is planned', () async {
    final stew = await recipes
        .createRecipeOfflineFirst(const CreateRecipeRequest(title: 'Stew'));
    await recipes.drainOutboxOnce();
    final synced = recipeServer.recipes.keys.single;

    final friday = await meals.createOfflineFirst(CreateMealPlanRequest(
      groupId: _groupId,
      date: '2026-10-16',
      entry: RecipeMeal(stew.id),
    ));
    expect(friday.entry.recipeId, synced);
    await meals.drainOutboxOnce();

    expect(mealServer.creates.single['recipe_id'], synced);
    expect(await db.outboxCount(), 0);
  });

  test('a planned meal changed to it from there names it too', () async {
    final stew = await recipes
        .createRecipeOfflineFirst(const CreateRecipeRequest(title: 'Stew'));
    await recipes.drainOutboxOnce();
    final synced = recipeServer.recipes.keys.single;
    final now = DateTime.utc(2026, 10);
    final changed = await meals.updateOfflineFirst(
      MealPlan(
        id: '00000000-0000-0000-0000-000000000009',
        groupId: _groupId,
        date: now,
        slot: 'dinner',
        entry: const EatingOut(),
        servings: 2,
        createdAt: now,
        updatedAt: now,
      ),
      UpdateMealPlanRequest.entry(
          const EatingOut(), Leftovers(recipeId: stew.id)),
    );
    expect(changed.entry.recipeId, synced);
    final op =
        (await db.getOutboxOpsByType(MealPlanRepository.updateType)).single;
    expect(op.payloadJson, isNot(contains(stew.id)));
  });

  test('one recipe sync sends every recipe made offline, not the first 25',
      () async {
    for (var i = 0; i < 30; i++) {
      await recipes
          .createRecipeOfflineFirst(CreateRecipeRequest(title: 'Recipe $i'));
    }

    await recipes.drainOutboxOnce();

    expect(recipeServer.recipes, hasLength(30));
    expect(await db.outboxCount(), 0);
  });
}
