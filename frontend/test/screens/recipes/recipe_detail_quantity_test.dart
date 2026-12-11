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

// The recipe page writes amounts the way cook mode does ("½", not "0.5") and
// with the reader's decimal comma ("0,33" in German).

const _id = 'recipe-1';

final _recipe = Recipe(
  id: _id,
  title: 'Dressing',
  description: '',
  prepTime: 5,
  cookTime: 0,
  servings: 2,
  visibility: RecipeVisibility.private,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

RecipeIngredient _ingredient(
        String id, String name, double qty, String unit, int position) =>
    RecipeIngredient.fromJson({
      'id': id,
      'recipe_id': _id,
      'name': name,
      'quantity': qty,
      'unit': unit,
      'raw_text': '$qty $unit $name',
      'position': position,
    });

class _Recipes implements RecipeService {
  @override
  Future<Recipe> getRecipe(String id) async => _recipe;

  @override
  Future<List<RecipeIngredient>> getRecipeIngredients(String recipeId) async =>
      [
        _ingredient('i1', 'Senf', 0.5, 'TL', 0),
        _ingredient('i2', 'Olivenöl', 0.33, 'l', 1),
      ];

  @override
  Future<List<RecipeStep>> getRecipeSteps(String recipeId) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  testWidgets('ingredient amounts read like cook mode, in the reader\'s locale',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(500, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    final repo = RecipeRepository(db: db, remote: _Recipes(), autoSync: false);

    await tester.pumpWidget(ProviderScope(
      overrides: [recipeRepositoryProvider.overrideWith((ref) async => repo)],
      child: const MaterialApp(
        locale: Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: RecipeDetailScreen(recipeId: _id),
      ),
    ));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('Senf'), findsOneWidget);
    // Amount and unit are held together by a no-break space.
    expect(find.text('½\u00a0TL'), findsOneWidget);
    expect(find.text('0,33\u00a0l'), findsOneWidget);
  });
}
