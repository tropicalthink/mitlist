import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/recipes/cook_mode_screen.dart';
import 'package:mitlist/screens/recipes/recipe_detail_screen.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/widgets/app_button.dart';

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

void main() {
  testWidgets('Cook opens at the servings the meal was planned for', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(500, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    final repo = RecipeRepository(db: db, remote: _Recipes(), autoSync: false);
    // The app router's recipeCook route, which reads the same extra.
    final router = GoRouter(initialLocation: '/r/$_id', routes: [
      GoRoute(
        path: '/r/:recipeId',
        builder: (_, __) =>
            const RecipeDetailScreen(recipeId: _id, plannedServings: 6),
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
      overrides: [recipeRepositoryProvider.overrideWith((ref) async => repo)],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final l10n = AppLocalizations.of(tester.element(find.text('Lentil soup')))!;

    await tester.tap(find.widgetWithText(AppButton, l10n.recipeDetailCook));
    await tester.pumpAndSettle();

    expect(find.text(l10n.cookModeStartCooking), findsOneWidget);
    expect(find.text('6'), findsOneWidget);
    expect(find.textContaining('300 g'), findsAtLeastNWidgets(1));
  });
}
