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
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/services/scan/canonical_link_service.dart';
import 'package:mitlist/services/scan/canonical_resolver_service.dart';
import 'package:mitlist/services/scan/resolution/resolution_features.dart';
import 'package:mitlist/sheets/recipe_add_to_list_sheet.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/widgets/animated_check_toggle.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fakes.dart';

// Pancakes for 2: 200 g flour, 2 eggs, 50 g sugar.

const _recipeId = 'pancakes';

RecipeIngredient _ingredient(String id, String name, double qty, String unit) =>
    RecipeIngredient(
      id: id,
      recipeId: _recipeId,
      name: name,
      quantity: qty,
      unit: unit,
      rawText: '',
    );

final _ingredients = [
  _ingredient('flour', 'flour', 200, 'g'),
  _ingredient('eggs', 'eggs', 2, ''),
  _ingredient('sugar', 'sugar', 50, 'g'),
];

class _NoRecipes implements RecipeService {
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

class _Harness {
  _Harness(this.db, this.lists);
  final AppDatabase db;
  final ListRepository lists;

  Future<void> putOnList(String name, double qty, String unit,
      {bool checked = false}) async {
    final now = DateTime.utc(2026, 1, 1);
    await db.into(db.listItemsTable).insert(ListItemsTableCompanion.insert(
          id: 'row-$name',
          listId: 'groceries',
          name: name,
          quantity: qty,
          unit: unit,
          checked: checked,
          position: 0,
          createdAt: now,
          updatedAt: now,
        ));
  }

  Future<List<(String, double, String, bool)>> listRows() async {
    final items = await lists.getItemsByListOnce('groceries');
    final rows = items
        .map((i) => (i.name, i.quantity, i.unit, i.checked))
        .toList()
      ..sort((a, b) => a.$1.compareTo(b.$1));
    return rows;
  }
}

Future<_Harness> _harness() async {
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
  return _Harness(
    db,
    ListRepository(db: db, remote: FakeListService(), autoSync: false),
  );
}

/// Opens the sheet for the pancakes from a button, as the recipe screen does.
Future<void> _openSheet(
  WidgetTester tester,
  _Harness h, {
  int? servings,
  Locale locale = const Locale('en'),
}) async {
  await tester.binding.setSurfaceSize(const Size(500, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final now = DateTime.utc(2026, 1, 1);
  final recipes =
      RecipeRepository(db: h.db, remote: _NoRecipes(), autoSync: false);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      recipeRepositoryProvider.overrideWith((ref) async => recipes),
      listRepositoryProvider.overrideWith((ref) async => h.lists),
      appDatabaseProvider.overrideWithValue(h.db),
      grocerySeedProvider.overrideWith((ref) async {}),
      canonicalLinkServiceProvider.overrideWithValue(_NoLinks(h.db)),
      cachedGroupsProvider.overrideWith((ref) async => [
            Group(id: 'g1', name: 'Home', createdAt: now, updatedAt: now),
          ]),
    ],
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => RecipeAddToListSheet.show(
              context,
              recipeId: _recipeId,
              recipeTitle: 'Pancakes',
              recipeServings: 2,
              servings: servings,
              ingredients: _ingredients,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(RecipeAddToListSheet)))!;

Future<void> _untick(WidgetTester tester, String name) async {
  final row = find.ancestor(of: find.text(name), matching: find.byType(Row));
  await tester.tap(find.descendant(
      of: row.first, matching: find.byType(AnimatedCheckToggle)));
  await tester.pump();
}

Future<void> _tapButton(WidgetTester tester, String text) async {
  final button = find.descendant(
      of: find.byType(RecipeAddToListSheet),
      matching: find.widgetWithText(AppButton, text));
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      "Add only what's missing buys for the servings shown and leaves out "
      'unticked ingredients', (tester) async {
    final h = await _harness();
    await h.putOnList('eggs', 1, '');

    await _openSheet(tester, h, servings: 6);
    await _untick(tester, 'Sugar');
    await _tapButton(tester, _l10n(tester).recipeAddOnlyMissing);

    // Eggs were already on the list; flour for 6 is three times the 200 g
    // written for 2; sugar was unticked.
    expect(await h.listRows(), [
      ('eggs', 1.0, '', false),
      ('flour', 600.0, 'g', false),
    ]);
  });

  testWidgets(
      "Add only what's missing adds back an ingredient ticked off on the "
      'last shop', (tester) async {
    final h = await _harness();
    await h.putOnList('flour', 500, 'g', checked: true);

    await _openSheet(tester, h);
    await _tapButton(tester, _l10n(tester).recipeAddOnlyMissing);

    // The bought line keeps its tick; the flour goes on again beside it.
    expect(await h.listRows(), [
      ('eggs', 2.0, '', false),
      ('flour', 500.0, 'g', true),
      ('flour', 200.0, 'g', false),
      ('sugar', 50.0, 'g', false),
    ]);
  });

  // The recipe's "eggs" is the "Eggs" on the list: Add to list tops that
  // line up instead of adding a second one beside it.
  testWidgets('Add to list tops up a line written another way', (tester) async {
    final h = await _harness();
    await h.putOnList('Eggs', 1, '');

    await _openSheet(tester, h);
    await _tapButton(tester, _l10n(tester).recipeAddToList);

    expect(await h.listRows(), [
      ('Eggs', 3.0, '', false),
      ('flour', 200.0, 'g', false),
      ('sugar', 50.0, 'g', false),
    ]);
  });

  testWidgets('an added ingredient says which recipe it is for in German',
      (tester) async {
    final h = await _harness();

    await _openSheet(tester, h, locale: const Locale('de'));
    await _tapButton(tester, _l10n(tester).recipeAddToList);

    final items = await h.lists.getItemsByListOnce('groceries');
    expect(items, hasLength(3));
    expect(items.map((i) => i.note).toSet(), {'Aus dem Rezept: Pancakes'});
  });
}
