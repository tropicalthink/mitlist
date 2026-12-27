import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
import '../../support/meal_plan.dart';

// plans/064 target: taps to plan seven empty dinners from the meal plan
// screen. Run: flutter test test/screens/meal_plans/meal_plan_taps_test.dart

const _groupId = '11111111-1111-1111-1111-111111111111';

Recipe _recipe(int i) => Recipe.fromJson({
      'id': 'recipe-$i',
      'title': 'Dish $i',
      'servings': 4,
      'created_at': '2026-01-0${i + 1}T00:00:00Z',
      'updated_at': '2026-01-0${i + 1}T00:00:00Z',
    });

class _QuietSse extends SseService {
  _QuietSse() : super(FakeTokenStore());
  @override
  Stream<SseEvent> get events => const Stream.empty();
  @override
  Future<void> connect(String groupId) async {}
}

/// A household with nothing planned yet; the server is otherwise out of
/// reach, so every plan stays queued on the device.
class _MealPlans implements MealPlanService {
  @override
  Future<List<dynamic>> listMealPlansRaw(
    String groupId, {
    required String from,
    required String to,
  }) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

class _OfflineRecipes implements RecipeService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

class _Planner {
  final WidgetTester tester;
  final AppDatabase db;
  int taps = 0;
  _Planner(this.tester, this.db);

  Future<void> tap(Finder finder) async {
    taps++;
    await tester.tap(finder);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// The dinners queued on this device, one date each.
  Future<Set<String>> plannedDinnerDays() async => {
        for (final c in await MealPlanRepository.pendingChanges(db))
          if (c.plan?.slot == 'dinner') MealPlanRepository.day(c.plan!.date),
      };
}

Future<_Planner> _open(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(1200, 4000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final db = AppDatabase(drift.DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  ));
  addTearDown(() => db.close());
  final recipeRepo = RecipeRepository(db: db, remote: _OfflineRecipes());
  await recipeRepo.cacheRecipes([for (var i = 0; i < 7; i++) _recipe(i)]);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      sseServiceProvider.overrideWithValue(_QuietSse()),
      mealPlanRepositoryProvider.overrideWith((ref) async =>
          MealPlanRepository(db: db, remote: _MealPlans(), autoSync: false)),
      recipeRepositoryProvider.overrideWith((ref) async => recipeRepo),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const MealPlanScreen(groupId: _groupId),
    ),
  ));
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return _Planner(tester, db);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('one dinner at a time: Add meal, then a recipe, per day',
      (tester) async {
    final planner = await _open(tester);
    for (var day = 0; day < 7; day++) {
      await planner.tap(dayAdds.at(day));
      // The first recipe in the picker.
      await planner.tap(find.text('Dish 6').last);
    }
    expect(await planner.plannedDinnerDays(), hasLength(7));
    // ignore: avoid_print
    print('taps to plan 7 dinners, one at a time: ${planner.taps}');
    expect(planner.taps, 14);
  });

  testWidgets('every empty dinner at once: Fill empty dinners', (tester) async {
    final planner = await _open(tester);
    await planner.tap(find.text('Fill empty dinners'));
    expect(await planner.plannedDinnerDays(), hasLength(7));
    // ignore: avoid_print
    print('taps to plan 7 dinners, filled: ${planner.taps}');
    expect(planner.taps, 1);
  });
}
