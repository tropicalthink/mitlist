import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/recipes/cookbooks_screen.dart';
import 'package:mitlist/screens/recipes/recipe_detail_screen.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';

// Only a recipe's or cookbook's owner may share, edit or delete it (the
// server answers 403 to anyone else). A housemate's is offered none of that.

const _me = 'me';
const _sam = 'sam';

Recipe _recipe(String id, String owner) => Recipe.fromJson({
      'id': id,
      'user_id': owner,
      'title': 'Lentil soup',
      'visibility': RecipeVisibility.household,
      'group_id': 'g1',
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-01-01T00:00:00Z',
    });

RecipeCollection _cookbook(String id, String name, String owner) =>
    RecipeCollection.fromJson({
      'id': id,
      'user_id': owner,
      'name': name,
      'recipe_count': 0,
      'group_id': 'g1',
      'created_at': '2026-01-01T00:00:00Z',
    });

class _Recipes implements RecipeService {
  _Recipes({this.recipe, this.cookbooks = const []});
  final Recipe? recipe;
  final List<RecipeCollection> cookbooks;

  @override
  Future<Recipe> getRecipe(String id) async => recipe!;
  @override
  Future<List<RecipeIngredient>> getRecipeIngredients(String recipeId) async =>
      const [];
  @override
  Future<List<RecipeStep>> getRecipeSteps(String recipeId) async => const [];
  @override
  Future<List<RecipeCollection>> listCollections(
          {int limit = 50, int offset = 0, String? groupId}) async =>
      cookbooks;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Future<AppLocalizations> _pump(
    WidgetTester tester, RecipeService service, Widget screen) async {
  late AppLocalizations l10n;
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final db = AppDatabase(drift.DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  ));
  addTearDown(db.close);
  final repo = RecipeRepository(db: db, remote: service, autoSync: false);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      recipeRepositoryProvider.overrideWith((ref) async => repo),
      currentUserIdProvider.overrideWith((ref) async => _me),
      cachedGroupsProvider.overrideWith((ref) async => const <Group>[]),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(builder: (context) {
        l10n = AppLocalizations.of(context)!;
        return screen;
      }),
    ),
  ));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  return l10n;
}

void main() {
  testWidgets("a housemate's recipe offers no share and no delete",
      (tester) async {
    final l10n = await _pump(tester, _Recipes(recipe: _recipe('r1', _sam)),
        const RecipeDetailScreen(recipeId: 'r1'));

    expect(find.text('Lentil soup'), findsWidgets);
    expect(find.byTooltip(l10n.recipeDetailShareTooltip), findsNothing);
    await tester.tap(find.byTooltip(l10n.commonOptions));
    await tester.pumpAndSettle();
    // Filing it in one of your cookbooks is still yours to do.
    expect(find.text(l10n.recipeDetailAddToCookbook), findsOneWidget);
    expect(find.text(l10n.recipeDetailDeleteTooltip), findsNothing);
  });

  testWidgets('your own recipe still offers share and delete', (tester) async {
    final l10n = await _pump(tester, _Recipes(recipe: _recipe('r1', _me)),
        const RecipeDetailScreen(recipeId: 'r1'));

    expect(find.byTooltip(l10n.recipeDetailShareTooltip), findsOneWidget);
    await tester.tap(find.byTooltip(l10n.commonOptions));
    await tester.pumpAndSettle();
    expect(find.text(l10n.recipeDetailDeleteTooltip), findsOneWidget);
  });

  testWidgets("a housemate's cookbook has no edit or delete menu",
      (tester) async {
    final l10n = await _pump(
        tester,
        _Recipes(cookbooks: [
          _cookbook('c1', 'Weeknights', _me),
          _cookbook('c2', 'Soups', _sam),
        ]),
        const CookbooksScreen());

    expect(find.text('Weeknights'), findsOneWidget);
    expect(find.text('Soups'), findsOneWidget);
    // One options menu: on the cookbook that is yours.
    expect(find.byTooltip(l10n.commonOptions), findsOneWidget);
    await tester.tap(find.byTooltip(l10n.commonOptions));
    await tester.pumpAndSettle();
    expect(find.text(l10n.cookbooksEdit), findsOneWidget);
  });
}
