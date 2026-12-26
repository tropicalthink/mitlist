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

// plans/051 finding 11: the planner opens on today, a day with nothing
// planned is one line, and a day shows only the meals it has plus one
// "Add meal".

const _groupId = '11111111-1111-1111-1111-111111111111';
const _recipeId = '22222222-2222-2222-2222-000000000001';

DateTime get _today {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

class _QuietSse extends SseService {
  _QuietSse() : super(FakeTokenStore());
  @override
  Stream<SseEvent> get events => const Stream.empty();
  @override
  Future<void> connect(String groupId) async {}
}

class _MealPlans implements MealPlanService {
  @override
  Future<List<dynamic>> listMealPlansRaw(
    String groupId, {
    required String from,
    required String to,
  }) async =>
      [
        {
          'id': 'plan-1',
          'group_id': _groupId,
          // Tomorrow's dinner.
          'date': DateFormat('yyyy-MM-dd')
              .format(_today.add(const Duration(days: 1))),
          'slot': 'dinner',
          'recipe_id': _recipeId,
          'servings': 4,
          'created_at': '2026-01-01T00:00:00Z',
          'updated_at': '2026-01-01T00:00:00Z',
        },
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

class _Recipes implements RecipeService {
  @override
  Future<Recipe> getRecipe(String id) async => Recipe.fromJson({
        'id': id,
        'title': 'Thai green curry',
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      });

  @override
  Future<List<Recipe>> listRecipes({
    int limit = 50,
    int offset = 0,
    String? groupId,
    List<String> tags = const [],
    String? search,
  }) async =>
      [
        Recipe.fromJson({
          'id': '22222222-2222-2222-2222-000000000002',
          'title': 'Shakshuka',
          'servings': 2,
          'created_at': '2026-01-01T00:00:00Z',
          'updated_at': '2026-01-01T00:00:00Z',
        }),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late AppLocalizations l10n;

  Future<void> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(500, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_QuietSse()),
          mealPlanRepositoryProvider.overrideWith(
            (ref) async => MealPlanRepository(db: db, remote: _MealPlans()),
          ),
          recipeRepositoryProvider.overrideWith(
            (ref) async => RecipeRepository(db: db, remote: _Recipes()),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              l10n = AppLocalizations.of(context)!;
              return const MealPlanScreen(groupId: _groupId);
            },
          ),
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('opens on the seven days from today', (tester) async {
    await pump(tester);

    final days = [
      for (var i = 0; i < 7; i++)
        DateFormat.MMMd('en').format(_today.add(Duration(days: i))),
    ];
    for (final d in days) {
      expect(find.textContaining(d), findsWidgets, reason: d);
    }
    final yesterday =
        DateFormat.MMMd('en').format(_today.subtract(const Duration(days: 1)));
    expect(find.textContaining(yesterday), findsNothing);
  });

  testWidgets('only planned meals show, and every day takes one more', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('Thai green curry'), findsOneWidget);
    // A dinner alone on its day need not say that it is one.
    expect(find.text(l10n.mealPlanDinner), findsNothing);
    // No empty Breakfast or Lunch slots anywhere in the week.
    expect(find.text(l10n.mealPlanBreakfast), findsNothing);
    expect(find.text(l10n.mealPlanLunch), findsNothing);
    // Six free days, each one line to press, and a plus on the planned one.
    expect(find.bySemanticsLabel(RegExp('^${l10n.mealPlanAddMeal}, ')),
        findsNWidgets(6));
    expect(find.byTooltip(l10n.mealPlanAddMeal), findsOneWidget);
  });

  testWidgets("a day's Add meal offers the meals it does not have yet", (
    tester,
  ) async {
    await pump(tester);

    // Tomorrow has its dinner.
    await tester.tap(find.byTooltip(l10n.mealPlanAddMeal));
    await tester.pumpAndSettle();

    expect(find.text(l10n.mealPlanBreakfast), findsOneWidget);
    expect(find.text(l10n.mealPlanLunch), findsOneWidget);
    // Dinner is planned already.
    expect(find.text(l10n.mealPlanDinner), findsNothing);
  });

  // plans/052 journey 4 asked for fewer than four taps. A day's Add meal
  // opens the recipes with the meal already chosen (dinner when it is free)
  // and the household's usual servings, so picking the recipe plans it.
  testWidgets('adding a meal takes two taps: Add meal, then the recipe', (
    tester,
  ) async {
    await pump(tester);

    // Today has nothing planned yet.
    await tester
        .tap(find.bySemanticsLabel(RegExp('^${l10n.mealPlanAddMeal}, ')).first);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.tap(find.text('Shakshuka'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(find.text('Shakshuka'), findsOneWidget);
    // Planned for 4 like the rest of the week, not the recipe's 2.
    expect(find.text(l10n.mealPlanServings(4)), findsNWidgets(2));
  });

  // Journey 4: removing a planned meal is quick, so it can be taken back.
  testWidgets('a removed meal can be put back', (tester) async {
    await pump(tester);

    await tester.tap(find.byTooltip(l10n.commonOptions));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.commonRemove));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(find.text('Thai green curry'), findsNothing);
    expect(
      find.text(l10n.mealPlanRemovedSnackbar('Thai green curry')),
      findsOneWidget,
    );

    await tester.tap(find.text(l10n.commonUndo));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(find.text('Thai green curry'), findsOneWidget);
    expect(find.text(l10n.mealPlanServings(4)), findsOneWidget);
  });
}
