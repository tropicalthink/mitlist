import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/sheets/recipe_add_to_list_sheet.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/recipes/cook_mode_screen.dart';
import 'package:mitlist/screens/recipes/recipe_detail_screen.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fakes.dart';

// Journey 4: a meal planned for 6 opens in cook mode for 6, not for the
// recipe's own 4.

const _id = 'recipe-1';

final _recipe = Recipe(
  id: _id,
  title: 'Lentil soup',
  description: '',
  prepTime: 10,
  cookTime: 30,
  servings: 4,
  visibility: RecipeVisibility.private,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

class _Recipes implements RecipeService {
  @override
  Future<Recipe> getRecipe(String id) async => _recipe;

  @override
  Future<List<RecipeIngredient>> getRecipeIngredients(String recipeId) async =>
      [
        RecipeIngredient.fromJson({
          'id': 'i1',
          'recipe_id': _id,
          'name': 'red lentils',
          'quantity': 200,
          'unit': 'g',
          'raw_text': '200 g red lentils',
          'position': 0,
        }),
        // A range, as the server sends it: amounts are strings.
        RecipeIngredient.fromJson({
          'id': 'i2',
          'recipe_id': _id,
          'name': 'white vinegar',
          'quantity': '2',
          'quantity_max': '3',
          'unit': 'tbsp',
          'raw_text': '2-3 tbsp white vinegar',
          'position': 1,
        }),
      ];

  @override
  Future<List<RecipeStep>> getRecipeSteps(String recipeId) async => const [
        RecipeStep(
          id: 's1',
          recipeId: _id,
          name: '',
          description: 'Simmer until soft',
          position: 0,
        ),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Future<AppLocalizations> _open(
  WidgetTester tester, {
  int? planned,
  double width = 500,
  Locale? locale,
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(Size(width, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final db = AppDatabase(drift.DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  ));
  addTearDown(db.close);
  final repo = RecipeRepository(db: db, remote: _Recipes(), autoSync: false);
  final lists =
      ListRepository(db: db, remote: FakeListService(), autoSync: false);
  final now = DateTime.utc(2026, 1, 1);
  // The app router's recipeCook route, which reads the same extra.
  final router = GoRouter(initialLocation: '/r/$_id', routes: [
    GoRoute(
      path: '/r/:recipeId',
      builder: (_, __) =>
          RecipeDetailScreen(recipeId: _id, plannedServings: planned),
      routes: [
        GoRoute(
          path: 'cook',
          name: 'recipeCook',
          builder: (_, state) {
            final extra = state.extra as Map<String, Object?>?;
            return CookModeScreen(
              recipeId: _id,
              recipe: extra?['recipe'] as Recipe?,
              ingredients: extra?['ingredients'] as List<RecipeIngredient>?,
              steps: extra?['steps'] as List<RecipeStep>?,
              servings: extra?['servings'] as int?,
            );
          },
        ),
      ],
    ),
  ]);
  addTearDown(router.dispose);

  await tester.pumpWidget(ProviderScope(
    overrides: [
      recipeRepositoryProvider.overrideWith((ref) async => repo),
      appDatabaseProvider.overrideWithValue(db),
      listRepositoryProvider.overrideWith((ref) async => lists),
      cachedGroupsProvider.overrideWith((ref) async => [
            Group(id: 'g1', name: 'Home', createdAt: now, updatedAt: now),
          ]),
      grocerySeedProvider.overrideWith((ref) async {}),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  ));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return AppLocalizations.of(tester.element(find.text('Lentil soup')))!;
}

void main() {
  testWidgets('Cook opens at the servings the meal was planned for', (
    tester,
  ) async {
    final l10n = await _open(tester, planned: 6);

    await tester.tap(find.widgetWithText(AppButton, l10n.recipeDetailCook));
    await tester.pumpAndSettle();

    expect(find.text(l10n.cookModeStartCooking), findsOneWidget);
    expect(find.text('6'), findsOneWidget);
    expect(find.textContaining('300 g'), findsAtLeastNWidgets(1));
  });

  testWidgets('the page lists the amounts for the planned servings',
      (tester) async {
    await _open(tester, planned: 6);

    // 200 g for the recipe's 4 is 300 g for the 6 the meal was planned for.
    expect(find.text('300 g'), findsOneWidget);
    expect(find.text('200 g'), findsNothing);
  });

  testWidgets('the servings stepper changes the amounts and what Cook opens',
      (tester) async {
    final l10n = await _open(tester);
    expect(find.text('200 g'), findsOneWidget);

    final more = find.byTooltip(l10n.mealPlanMoreServings);
    final fewer = find.byTooltip(l10n.mealPlanFewerServings);
    expect(tester.getSize(more).height, greaterThanOrEqualTo(44));
    expect(tester.getSize(fewer).width, greaterThanOrEqualTo(44));
    expect(find.bySemanticsLabel(l10n.recipeServesLabel(4)), findsOneWidget);

    await tester.tap(more);
    await tester.pump();
    await tester.tap(more);
    await tester.pump();
    // 200 g for 4 is 300 g for 6.
    expect(find.text('300 g'), findsOneWidget);
    expect(find.bySemanticsLabel(l10n.recipeServesLabel(6)), findsOneWidget);

    await tester.tap(find.widgetWithText(AppButton, l10n.recipeDetailCook));
    await tester.pumpAndSettle();
    expect(find.text(l10n.cookModeStartCooking), findsOneWidget);
    expect(find.text('6'), findsOneWidget);
    expect(find.textContaining('300 g'), findsAtLeastNWidgets(1));
  });

  testWidgets('Add to list opens at the servings the page shows',
      (tester) async {
    final l10n = await _open(tester, planned: 6);

    await tester
        .tap(find.widgetWithText(AppButton, l10n.recipeDetailAddToList).first);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final sheet = find.byType(RecipeAddToListSheet);
    expect(sheet, findsOneWidget);
    expect(
        find.descendant(of: sheet, matching: find.text('6')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.textContaining('300')),
        findsOneWidget);
  });

  testWidgets('a range reads as a range on the page and in cook mode',
      (tester) async {
    final l10n = await _open(tester, planned: 8);
    // 2-3 tbsp for the recipe's 4 is 4-6 tbsp for 8: one unit for both ends.
    expect(find.text('4–6 tbsp'), findsOneWidget);

    await tester.tap(find.widgetWithText(AppButton, l10n.recipeDetailCook));
    await tester.pumpAndSettle();
    expect(find.textContaining('4–6 tbsp'), findsAtLeastNWidgets(1));
  });

  testWidgets('the stepper never goes under one serving', (tester) async {
    final l10n = await _open(tester);
    final fewer = find.byTooltip(l10n.mealPlanFewerServings);
    for (var i = 0; i < 5; i++) {
      await tester.tap(fewer);
      await tester.pump();
    }
    expect(find.bySemanticsLabel(l10n.recipeServesLabel(1)), findsOneWidget);
    expect(find.text('50 g'), findsOneWidget);
  });

  testWidgets('the stepper fits at 360 wide in German', (tester) async {
    final l10n = await _open(
      tester,
      planned: 6,
      width: 360,
      locale: const Locale('de'),
    );
    expect(tester.takeException(), isNull);
    expect(find.text(l10n.recipeDetailServings), findsOneWidget);
    expect(find.text('300 g'), findsOneWidget);
  });
}
