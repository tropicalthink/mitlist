import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/list_provider.dart'
    show appDatabaseProvider, sseServiceProvider;
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/meal_plans/meal_plan_screen.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../../support/fakes.dart';
import '../../support/frame_clock.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';
const _slots = ['breakfast', 'lunch', 'dinner'];
const _meals = 5;

/// The planner's week starts on Sunday; meal i goes on its first two days.
DateTime _day(int i) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  return today.subtract(Duration(days: today.weekday % 7 - i ~/ _slots.length));
}

String _recipeId(int i) => '22222222-2222-2222-2222-00000000000$i';

Recipe _recipe(int i) => Recipe.fromJson({
      'id': _recipeId(i),
      'title': 'Dish $i',
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-01-01T00:00:00Z',
    });

class _QuietSse extends SseService {
  _QuietSse() : super(FakeTokenStore());

  @override
  Stream<SseEvent> get events => const Stream.empty();

  @override
  Future<void> connect(String groupId) async {}
}

/// Both servers answer after [latency]; the test opens the planner once on a
/// fast link (which saves the week) and measures the second open on a slow
/// one.
Duration latency = Duration.zero;

class _MealPlans implements MealPlanService {
  @override
  Future<List<dynamic>> listMealPlansRaw(
    String groupId, {
    required String from,
    required String to,
  }) async {
    await Future<void>.delayed(latency);
    return [
      for (var i = 0; i < _meals; i++)
        {
          'id': 'plan-$i',
          'group_id': _groupId,
          'date': DateFormat('yyyy-MM-dd').format(_day(i)),
          'slot': _slots[i % _slots.length],
          'recipe_id': _recipeId(i),
          'servings': 2,
          'created_at': '2026-01-01T00:00:00Z',
          'updated_at': '2026-01-01T00:00:00Z',
        },
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

class _Recipes implements RecipeService {
  int requests = 0;

  @override
  Future<Recipe> getRecipe(String id) async {
    requests++;
    await Future<void>.delayed(latency);
    return _recipe(int.parse(id.substring(id.length - 1)));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'a planned week reopens from the device with every meal named in one '
      'round trip', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 4000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(() => db.close());
    final recipes = _Recipes();
    final recipeRepo = RecipeRepository(db: db, remote: recipes);
    // Three of the five recipes are saved on the device; two only on the
    // server.
    await recipeRepo.cacheRecipes([_recipe(0), _recipe(1), _recipe(2)]);

    Widget planner() => ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            sseServiceProvider.overrideWithValue(_QuietSse()),
            mealPlanRepositoryProvider.overrideWith((ref) async =>
                MealPlanRepository(db: db, remote: _MealPlans())),
            recipeRepositoryProvider.overrideWith((ref) async => recipeRepo),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const MealPlanScreen(groupId: _groupId),
          ),
        );

    bool named() => List.generate(_meals, (i) => 'Dish $i')
        .every((t) => find.text(t).evaluate().isNotEmpty);

    await tester.pumpWidget(planner());
    await pumpUntil(tester, named);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    latency = const Duration(seconds: 1);
    recipes.requests = 0;
    await tester.pumpWidget(planner());
    final ms = await pumpUntil(tester, named);
    // ignore: avoid_print
    print('B3 meal plan reopen: every meal named in $ms ms, '
        '${recipes.requests} recipe requests');
    expect(ms, lessThanOrEqualTo(latency.inMilliseconds + 16));
    expect(recipes.requests, 2);
    await tester.pump(const Duration(seconds: 3));
  });
}
