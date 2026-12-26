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

// The server takes a recipe's dinners away with the recipe. A dinner planned
// here and not sent yet has to go the same way: sent after the recipe was
// deleted it is answered 404 and stayed as a change that failed, and when
// the recipe itself was never sent, the dinner named it by an id only this
// device knew.

const _groupId = 'g1';

class _Meals implements MealPlanService {
  _Meals(this.recipes);

  final RecipeServer recipes;
  final asked = <Map<String, dynamic>>[];
  final creates = <Map<String, dynamic>>[];

  @override
  Future<MealPlan> createMealPlanRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    asked.add(body);
    final recipeId = body['recipe_id'];
    if (recipeId != null && !recipes.recipes.containsKey(recipeId)) {
      throw notFound('/meal-plans');
    }
    creates.add(body);
    return MealPlan.fromJson({
      'id': '00000000-0000-0000-0000-00000000000${creates.length}',
      'group_id': _groupId,
      'date': body['date'],
      'slot': body['slot'] ?? 'dinner',
      'kind': body['kind'] ?? 'recipe',
      'recipe_id': recipeId,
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
    db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    recipeServer = RecipeServer();
    mealServer = _Meals(recipeServer);
    recipes = RecipeRepository(db: db, remote: recipeServer, autoSync: false);
    meals = MealPlanRepository(db: db, remote: mealServer, autoSync: false);
  });

  tearDown(() => db.close());

  Future<MealPlan> plan(String recipeId, {MealEntry? entry}) =>
      meals.createOfflineFirst(CreateMealPlanRequest(
        groupId: _groupId,
        date: '2026-10-14',
        entry: entry ?? RecipeMeal(recipeId),
        servings: 2,
      ));

  Future<void> sync() async {
    await recipes.drainOutboxOnce();
    await meals.drainOutboxOnce();
  }

  test(
      'a recipe written, planned and deleted before anything was sent: '
      'nothing is sent, nothing fails', () async {
    final stew = await recipes
        .createRecipeOfflineFirst(const CreateRecipeRequest(title: 'Stew'));
    final dinner = await plan(stew.id);
    // The plan still shows the dinner; they change its servings, too.
    await meals.updateOfflineFirst(
        dinner, const UpdateMealPlanRequest(servings: 3));

    await recipes.deleteRecipeOfflineFirst(stew.id);
    await sync();

    expect(mealServer.asked, isEmpty);
    expect(await db.outboxCount(), 0);
    expect(await db.outboxFailedCount(), 0);
  });

  test('deleting a recipe the server has takes its unsent dinners along',
      () async {
    final stew = await recipes
        .createRecipeOfflineFirst(const CreateRecipeRequest(title: 'Stew'));
    await recipes.drainOutboxOnce();
    await plan(stew.id);
    await plan(stew.id, entry: Leftovers(recipeId: stew.id));

    await recipes.deleteRecipeOfflineFirst(stew.id);
    await sync();

    // The leftovers night stays, of nothing; the dinner went.
    expect(mealServer.creates.single['kind'], 'leftovers');
    expect(mealServer.creates.single['recipe_id'], isNull);
    expect(mealServer.asked, hasLength(1));
    expect(await db.outboxCount(), 0);
  });

  test(
      'a dinner whose recipe a housemate deleted meanwhile goes with it '
      'when it is sent', () async {
    final stew = await recipes
        .createRecipeOfflineFirst(const CreateRecipeRequest(title: 'Stew'));
    await recipes.drainOutboxOnce();
    final dinner = await plan(stew.id);
    await meals.updateOfflineFirst(
        dinner, const UpdateMealPlanRequest(servings: 3));
    recipeServer.recipes.clear();

    await meals.drainOutboxOnce();

    expect(mealServer.creates, isEmpty);
    expect(await db.outboxCount(), 0);
    expect(await db.outboxFailedCount(), 0);
  });
}
