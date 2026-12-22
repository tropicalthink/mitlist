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

// A recipe typed in without times shows what it has, not "Not set" twice.

Recipe _recipe({required int prep, required int cook, String nutrition = ''}) =>
    Recipe(
      id: 'r1',
      title: 'Lentil soup',
      description: '',
      prepTime: prep,
      cookTime: cook,
      servings: 4,
      nutritionJson: nutrition,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

class _Service implements RecipeService {
  _Service(this.recipe);
  final Recipe recipe;

  @override
  Future<Recipe> getRecipe(String id) async => recipe;

  @override
  Future<List<RecipeIngredient>> getRecipeIngredients(String recipeId) async =>
      const [];

  @override
  Future<List<RecipeStep>> getRecipeSteps(String recipeId) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Future<void> _open(WidgetTester tester, Recipe recipe) async {
  final db = AppDatabase(drift.DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  ));
  addTearDown(db.close);
  final repo =
      RecipeRepository(db: db, remote: _Service(recipe), autoSync: false);
  await tester.pumpWidget(ProviderScope(
    overrides: [recipeRepositoryProvider.overrideWith((ref) async => repo)],
    child: const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: RecipeDetailScreen(recipeId: 'r1'),
    ),
  ));
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('a recipe without times shows only its servings', (tester) async {
    await _open(tester, _recipe(prep: 0, cook: 0));

    expect(find.text('Lentil soup'), findsOneWidget);
    expect(find.text('Not set'), findsNothing);
    expect(find.text('Prep'), findsNothing);
    expect(find.text('Servings'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
  });

  testWidgets('nutrition reads as words, per serving', (tester) async {
    await _open(
        tester,
        _recipe(
          prep: 0,
          cook: 0,
          nutrition: '{"calories":"417 kcal","carbohydrateContent":"10 g",'
              '"sodiumContent":"143 mg","servingSize":"1 serving"}',
        ));

    expect(find.text('Nutrition per serving'), findsOneWidget);
    expect(find.text('417\u{a0}kcal · 10\u{a0}g carbs'), findsOneWidget);
    expect(find.text('143\u{a0}mg sodium'), findsOneWidget);
    expect(find.textContaining('carbohydrateContent'), findsNothing);
  });

  testWidgets('a recipe with times shows them', (tester) async {
    await _open(tester, _recipe(prep: 10, cook: 30));

    expect(find.text('10 min'), findsOneWidget);
    expect(find.text('30 min'), findsOneWidget);
    expect(find.text('Prep'), findsOneWidget);
  });
}
