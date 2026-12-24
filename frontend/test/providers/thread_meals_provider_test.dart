import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/providers/thread_meals_provider.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _group = '11111111-1111-1111-1111-111111111111';
const _recipe = '22222222-2222-2222-2222-222222222222';
String _meal(int i) => '33333333-3333-3333-3333-33333333333$i';

/// A housemate's dinners, two days from now, which this phone never read.
class _Meals implements MealPlanService {
  int asked = 0;
  bool offline = false;

  @override
  Future<List<dynamic>> listMealPlansRaw(
    String groupId, {
    required String from,
    required String to,
  }) async {
    asked++;
    if (offline) throw Exception('no route');
    return [
      for (var i = 0; i < 2; i++)
        {
          'id': _meal(i),
          'group_id': groupId,
          'recipe_id': _recipe,
          'date': MealPlanRepository.day(
              DateTime.now().add(const Duration(days: 2))),
          'slot': i == 0 ? 'dinner' : 'lunch',
          'created_at': '2026-12-01T10:00:00Z',
          'updated_at': '2026-12-01T10:00:00Z',
        },
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Recipes implements RecipeService {
  int asked = 0;

  @override
  Future<Recipe> getRecipe(String id) async {
    asked++;
    return Recipe.fromJson({
      'id': id,
      'group_id': _group,
      'title': 'Shakshuka',
      'created_at': '2026-12-01T10:00:00Z',
      'updated_at': '2026-12-01T10:00:00Z',
    });
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  late _Meals meals;
  late _Recipes recipes;
  late ProviderContainer container;

  setUp(() {
    final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    addTearDown(db.close);
    meals = _Meals();
    recipes = _Recipes();
    container = ProviderContainer(overrides: [
      mealPlanRepositoryProvider.overrideWith((ref) async =>
          MealPlanRepository(db: db, remote: meals, autoSync: false)),
      recipeRepositoryProvider.overrideWith((ref) async =>
          RecipeRepository(db: db, remote: recipes, autoSync: false)),
    ]);
    addTearDown(container.dispose);
    SharedPreferences.setMockInitialValues({'current_group_id': _group});
  });

  /// Draws the lines for [ids] and lets everything they ask be answered.
  Future<List<ThreadMeal?>> lines(List<String> ids) async {
    final subs = [
      for (final id in ids) container.listen(lineMealProvider(id), (_, __) {}),
    ];
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final out = [for (final sub in subs) sub.read()];
    for (final sub in subs) {
      sub.close();
    }
    return out;
  }

  // "for Friday's Shakshuka" showed only on a phone that had opened the meal
  // plan, not on the housemate's who was in the shop.
  test('a line names a dinner this phone never read, with one request',
      () async {
    final named = await lines([_meal(0), _meal(1)]);
    expect(named.map((m) => m?.title), ['Shakshuka', 'Shakshuka']);
    expect(meals.asked, 1);
    expect(recipes.asked, 1);
    await lines([_meal(0), _meal(1)]);
    expect(meals.asked, 1);
  });

  test('a meal that is not in the week ahead is asked for once', () async {
    expect(await lines([_meal(7)]), [null]);
    expect(await lines([_meal(7)]), [null]);
    expect(meals.asked, 1);
  });

  test('offline it stays quiet, and the line is named once online', () async {
    meals.offline = true;
    expect(await lines([_meal(0)]), [null]);
    expect(meals.asked, 1);
    await Future<void>.delayed(Duration.zero); // the line leaves the screen
    meals.offline = false;
    expect((await lines([_meal(0)])).single?.title, 'Shakshuka');
  });
}
