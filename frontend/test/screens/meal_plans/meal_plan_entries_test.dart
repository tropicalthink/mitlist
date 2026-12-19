import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/list_provider.dart'
    show appDatabaseProvider, sseServiceProvider;
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/meal_plans/meal_plan_screen.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/utils/calendar_days.dart';

import '../../support/fakes.dart';

// D-57: a night can be leftovers or eating out, not only a recipe. Run:
// flutter test test/screens/meal_plans/meal_plan_entries_test.dart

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

/// Nothing planned on the server, which is otherwise out of reach: every
/// plan stays queued on the device.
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

DateTime get _today {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

class _Planner {
  final WidgetTester tester;
  final AppDatabase db;
  int taps = 0;
  _Planner(this.tester, this.db);

  Future<void> tap(Finder finder) async {
    taps++;
    await tester.tap(finder);
    await settle();
  }

  Future<void> settle() async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// The day's "Add meal" ([offset] days from today, the first shown day).
  Finder addMeal(int offset) => find.text('Add meal').at(offset);

  /// What is planned for [day]'s [slot], as queued on this device.
  Future<MealEntry?> planned(DateTime day, String slot) async {
    MealEntry? entry;
    for (final c in await MealPlanRepository.pendingChanges(db)) {
      final plan = c.plan;
      if (plan != null &&
          plan.slot == slot &&
          MealPlanRepository.day(plan.date) == MealPlanRepository.day(day)) {
        entry = plan.entry;
      }
    }
    return entry;
  }
}

/// The meal plan on its first week, with seven recipes saved and [before]
/// already queued (planned earlier on this device).
Future<_Planner> _open(
  WidgetTester tester, {
  List<CreateMealPlanRequest> before = const [],
  bool? serverTakesEntries,
}) async {
  await tester.binding.setSurfaceSize(const Size(1200, 4000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final db = AppDatabase(drift.DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  ));
  addTearDown(() => db.close());
  final recipeRepo = RecipeRepository(db: db, remote: _OfflineRecipes());
  await recipeRepo.cacheRecipes([for (var i = 0; i < 7; i++) _recipe(i)]);
  final meals =
      MealPlanRepository(db: db, remote: _MealPlans(), autoSync: false);
  for (final r in before) {
    await meals.createOfflineFirst(r);
  }
  await tester.pumpWidget(ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      sseServiceProvider.overrideWithValue(_QuietSse()),
      mealPlanRepositoryProvider.overrideWith((ref) async => meals),
      recipeRepositoryProvider.overrideWith((ref) async => recipeRepo),
      serverFeaturesProvider.overrideWith((ref) async => (
            email: true,
            pinwallReminderEdit: true,
            memberStay: false,
            mealPlanEntries: serverTakesEntries,
            sections: false,
            expenseSplitEdit: true,
            recipeContentEdit: true,
            recurringAnchorDay: false,
            guestStart: false,
            spokenInvites: false,
            householdSeniority: false,
            memberMerge: false,
          )),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const MealPlanScreen(groupId: _groupId),
    ),
  ));
  final planner = _Planner(tester, db);
  await planner.settle();
  return planner;
}

CreateMealPlanRequest _dinner(DateTime day, MealEntry entry) =>
    CreateMealPlanRequest(
      groupId: _groupId,
      date: MealPlanRepository.day(day),
      entry: entry,
      servings: 2,
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Friday is eating out in two taps from the day', (tester) async {
    final planner = await _open(tester);
    final friday = (DateTime.friday - _today.weekday) % 7;

    await planner.tap(planner.addMeal(friday));
    await planner.tap(find.text('Eating out'));

    expect(await planner.planned(addDays(_today, friday), 'dinner'),
        const EatingOut());
    // ignore: avoid_print
    print('taps to plan eating out on Friday: ${planner.taps}');
    expect(planner.taps, lessThanOrEqualTo(2));
    // The day says so plainly, with no servings: nobody cooks.
    expect(find.text('Eating out'), findsOneWidget);
    expect(find.text('Dinner'), findsOneWidget);
    expect(find.textContaining('serving'), findsNothing);
  });

  testWidgets(
      'leftovers offer the recipe cooked in the last three days, or none',
      (tester) async {
    final cooked = addDays(_today, 1);
    final planner = await _open(tester,
        before: [_dinner(cooked, const RecipeMeal('recipe-3'))]);
    final cookedOn = DateFormat.EEEE('en').format(cooked);

    await planner.tap(planner.addMeal(3));
    expect(find.text('Cooked $cookedOn'), findsOneWidget);
    expect(find.text('Leftovers'), findsOneWidget, reason: 'or skip it');
    await planner.tap(find.text('Leftovers: Dish 3'));

    expect(await planner.planned(addDays(_today, 3), 'dinner'),
        const Leftovers(recipeId: 'recipe-3'));
    expect(find.text('Leftovers: Dish 3'), findsOneWidget);

    // Five days on, the dish is too old to be leftovers.
    await planner.tap(planner.addMeal(5));
    expect(find.textContaining('Leftovers: '), findsOneWidget,
        reason: 'only the planned day shows it, the picker does not');
    await planner.tap(find.text('Leftovers').last);
    expect(
        await planner.planned(addDays(_today, 5), 'dinner'), const Leftovers());
  });

  testWidgets('a night out takes a short note from its line', (tester) async {
    final planner = await _open(tester,
        before: [_dinner(addDays(_today, 2), const EatingOut())]);

    await planner.tap(find.text('Eating out'));
    await tester.enterText(find.byType(TextField), "  at Mira's ");
    await planner.tap(find.text('Save'));

    expect(await planner.planned(addDays(_today, 2), 'dinner'),
        const EatingOut(note: "at Mira's"));
    expect(find.text("at Mira's"), findsOneWidget);
  });

  testWidgets('Fill empty dinners leaves leftovers and eating out alone',
      (tester) async {
    final planner = await _open(tester, before: [
      _dinner(addDays(_today, 1), const EatingOut()),
      _dinner(addDays(_today, 4), const Leftovers()),
    ]);

    await planner.tap(find.text('Fill empty dinners'));

    expect(
        await planner.planned(addDays(_today, 1), 'dinner'), const EatingOut());
    expect(
        await planner.planned(addDays(_today, 4), 'dinner'), const Leftovers());
    for (final offset in [0, 2, 3, 5, 6]) {
      expect(await planner.planned(addDays(_today, offset), 'dinner'),
          isA<RecipeMeal>());
    }
  });

  testWidgets('a week of nights out has nothing to shop for', (tester) async {
    await _open(tester, before: [
      for (var i = 0; i < 7; i++)
        _dinner(addDays(_today, i), const EatingOut()),
    ]);
    expect(find.text('Shop for this week'), findsNothing);
    expect(find.text('Fill empty dinners'), findsNothing);
  });

  testWidgets('a server that cannot save them is not offered them',
      (tester) async {
    final planner = await _open(tester, serverTakesEntries: false);
    await planner.tap(planner.addMeal(0));
    expect(find.text('Dish 6'), findsWidgets, reason: 'the recipes still show');
    expect(find.text('Eating out'), findsNothing);
    expect(find.text('Leftovers'), findsNothing);
  });
}
