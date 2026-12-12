import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';

const _groupId = 'g1';

/// A server that has no meals yet.
class _EmptyServer implements MealPlanService {
  @override
  Future<List<dynamic>> listMealPlansRaw(
    String groupId, {
    required String from,
    required String to,
  }) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _NoRecipes implements RecipeRepository {
  @override
  Future<Recipe?> getRecipeOnce(String id) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _OfflineRecipes implements RecipeService {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  // Home's "Tonight" row reads this; it stays alive for the whole app, so
  // a meal planned for today must show without a pull to refresh.
  test("today's meals include one planned since they were read", () async {
    final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    addTearDown(db.close);
    final repo =
        MealPlanRepository(db: db, remote: _EmptyServer(), autoSync: false);
    final container = ProviderContainer(overrides: [
      mealPlanRepositoryProvider.overrideWith((ref) async => repo),
      recipeRepositoryProvider.overrideWith((ref) async => _NoRecipes()),
      recipeServiceProviderAsync.overrideWith((ref) async => _OfflineRecipes()),
    ]);
    addTearDown(container.dispose);

    expect(
        await container.read(todayMealPlansProvider(_groupId).future), isEmpty);

    await repo.createOfflineFirst(CreateMealPlanRequest(
      groupId: _groupId,
      date: DateFormat('yyyy-MM-dd').format(DateTime.now()),
      entry: const RecipeMeal('11111111-1111-1111-1111-111111111111'),
    ));

    final meals = await container.read(todayMealPlansProvider(_groupId).future);
    expect(meals.map((m) => m.plan.slot), ['dinner']);
  });
}
