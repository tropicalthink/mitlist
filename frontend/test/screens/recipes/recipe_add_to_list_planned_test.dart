import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/grocery_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/recipes/recipe_detail_screen.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/services/scan/canonical_link_service.dart';
import 'package:mitlist/services/scan/canonical_resolver_service.dart';
import 'package:mitlist/services/scan/resolution/resolution_features.dart';
import 'package:mitlist/sheets/recipe_add_to_list_sheet.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fakes.dart';

// A meal planned for 6 of a recipe written for 4: "Add to list" from that
// meal buys for 6, so 200 g of lentils becomes 300 g.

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
  Future<List<RecipeStep>> getRecipeSteps(String recipeId) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// The household knows no grocery items yet: lines match by name alone.
class _NoLinks extends CanonicalLinkService {
  _NoLinks(AppDatabase db) : super(CanonicalResolverService(db));

  @override
  Future<ResolutionContext?> prepareContext(
    String groupId, {
    List<String> listContext = const [],
  }) async =>
      null;

  @override
  Future<String?> resolveHighConfidence(
    String itemName,
    String groupId, {
    List<String> listContext = const [],
    ResolutionContext? context,
  }) async =>
      null;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'Add to list from a meal planned for 6 adds 300 g of the 200 g a '
      '4-serving recipe asks for', (tester) async {
    await tester.binding.setSurfaceSize(const Size(500, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    final now = DateTime.utc(2026, 1, 1);
    await db.into(db.listsTable).insert(ListsTableCompanion.insert(
          id: 'groceries',
          groupId: 'g1',
          name: 'Groceries',
          type: 'shopping',
          createdAt: now,
          updatedAt: now,
        ));
    final recipes =
        RecipeRepository(db: db, remote: _Recipes(), autoSync: false);
    final lists =
        ListRepository(db: db, remote: FakeListService(), autoSync: false);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        recipeRepositoryProvider.overrideWith((ref) async => recipes),
        listRepositoryProvider.overrideWith((ref) async => lists),
        appDatabaseProvider.overrideWithValue(db),
        grocerySeedProvider.overrideWith((ref) async {}),
        canonicalLinkServiceProvider.overrideWithValue(_NoLinks(db)),
        cachedGroupsProvider.overrideWith((ref) async => [
              Group(id: 'g1', name: 'Home', createdAt: now, updatedAt: now),
            ]),
      ],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: RecipeDetailScreen(recipeId: _id, plannedServings: 6),
      ),
    ));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final l10n = AppLocalizations.of(tester.element(find.text('Lentil soup')))!;

    await tester
        .tap(find.widgetWithText(AppButton, l10n.recipeDetailAddToList).first);
    await tester.pumpAndSettle();

    final sheet = find.byType(RecipeAddToListSheet);
    expect(
        find.descendant(of: sheet, matching: find.text('6')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('300 g')),
        findsOneWidget);

    await tester.tap(find.descendant(
        of: sheet,
        matching: find.widgetWithText(AppButton, l10n.recipeAddToList)));
    await tester.pumpAndSettle();

    final items = await lists.getItemsByListOnce('groceries');
    expect(items.map((i) => (i.name, i.quantity, i.unit)),
        [('red lentils', 300.0, 'g')]);
  });
}
