import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/recipes/recipe_detail_screen.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';

// plans/051 finding 20: Delete is not one tap away next to Share; it sits in
// the overflow menu and asks first. The "Updated" row is gone.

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
      const [];
  @override
  Future<List<RecipeStep>> getRecipeSteps(String recipeId) async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  testWidgets('delete sits in the overflow menu and asks first',
      (tester) async {
    late AppLocalizations l10n;
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    final repo = RecipeRepository(db: db, remote: _Recipes(), autoSync: false);
    await repo.cacheRecipes([_recipe]);

    await tester.pumpWidget(ProviderScope(
      overrides: [recipeRepositoryProvider.overrideWith((ref) async => repo)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (context) {
          l10n = AppLocalizations.of(context)!;
          return const RecipeDetailScreen(recipeId: _id);
        }),
      ),
    ));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(find.text('Lentil soup'), findsWidgets);
    expect(find.text(l10n.recipeDetailUpdated), findsNothing);
    // Not an app-bar button of its own.
    expect(find.byTooltip(l10n.recipeDetailDeleteTooltip), findsNothing);

    await tester.tap(find.byTooltip(l10n.commonOptions));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.recipeDetailDeleteTooltip));
    await tester.pumpAndSettle();

    expect(find.text(l10n.recipeDetailDeleteBody), findsOneWidget);
  });
}
