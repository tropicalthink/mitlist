// Adding a recipe to a list merges like a person would: each ingredient is
// linked to the household's grocery item and tops up the open line that is
// the same thing, its amount converted into that line's unit.

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

import '../support/fakes.dart';
import '../support/frame_clock.dart';

const _listId = 'groceries';

/// The household's grocery items, as the on-device resolver links them.
class _Links extends CanonicalLinkService {
  _Links(AppDatabase db, this.ids) : super(CanonicalResolverService(db));

  final Map<String, String> ids;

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
      ids[itemName];
}

class _NoRecipes implements RecipeService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

RecipeIngredient _ing(String name, double quantity, [String unit = '']) =>
    RecipeIngredient(
        id: name, recipeId: 'r1', name: name, quantity: quantity, unit: unit);

void main() {
  late AppDatabase db;
  late ListRepository lists;
  final now = DateTime.utc(2026, 1, 1);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    lists = ListRepository(db: db, remote: FakeListService(), autoSync: false);
    await db.into(db.listsTable).insert(ListsTableCompanion.insert(
          id: _listId,
          groupId: 'g1',
          name: 'Groceries',
          type: 'shopping',
          createdAt: now,
          updatedAt: now,
        ));
  });

  tearDown(() => db.close());

  Future<void> onList(String name, double quantity,
      {String unit = '',
      String? canonicalItemId,
      String note = '',
      bool checked = false}) async {
    final position = (await db.getItemsByListOnce(_listId)).length;
    await db.upsertListItemsRows([
      ListItemsTableCompanion(
        id: drift.Value('item-$position'),
        listId: const drift.Value(_listId),
        name: drift.Value(name),
        quantity: drift.Value(quantity),
        unit: drift.Value(unit),
        note: drift.Value(note),
        checked: drift.Value(checked),
        position: drift.Value(position),
        canonicalItemId: drift.Value(canonicalItemId),
        createdAt: drift.Value(now),
        updatedAt: drift.Value(now),
      ),
    ]);
  }

  /// Opens the sheet for a recipe for two with [ingredients], presses
  /// [button] and returns the list as it then is: name, amount, unit, note.
  Future<List<(String, double, String, String)>> addRecipe(
    WidgetTester tester,
    List<RecipeIngredient> ingredients, {
    String button = 'Add to list',
    int servings = 2,
    Locale locale = const Locale('en'),
    Future<void> Function()? before,
  }) async {
    final nav = GlobalKey<NavigatorState>();
    tester.view
      ..physicalSize = const Size(800, 2000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        listRepositoryProvider.overrideWith((ref) async => lists),
        recipeRepositoryProvider.overrideWith((ref) async =>
            RecipeRepository(db: db, remote: _NoRecipes(), autoSync: false)),
        cachedGroupsProvider.overrideWith((ref) async => [
              Group(id: 'g1', name: 'Home', createdAt: now, updatedAt: now),
            ]),
        grocerySeedProvider.overrideWith((ref) async {}),
        canonicalLinkServiceProvider.overrideWithValue(_Links(db, {
          'Zwiebeln': 'onion',
          'Weizenmehl': 'flour',
          'Mehl': 'flour',
          'Butter': 'butter',
          'Eier': 'egg',
        })),
      ],
      child: MaterialApp(
        navigatorKey: nav,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: Text('home')),
      ),
    ));
    nav.currentState!.push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        body: SingleChildScrollView(
          child: RecipeAddToListSheet(
            recipeId: 'r1',
            recipeTitle: 'Pasta',
            recipeServings: 2,
            ingredients: ingredients,
          ),
        ),
      ),
    ));
    await pumpUntil(tester, () => find.text(button).evaluate().isNotEmpty);
    // The page has finished sliding in.
    await tester.pump(const Duration(seconds: 1));
    for (var s = 2; s < servings; s++) {
      await tester.tap(find.byTooltip('Increase servings'));
      await tester.pump();
    }
    for (var s = 2; s > servings; s--) {
      await tester.tap(find.byTooltip('Decrease servings'));
      await tester.pump();
    }
    await before?.call();
    await tester.tap(find.text(button));
    await pumpUntil(
        tester, () => find.byType(RecipeAddToListSheet).evaluate().isEmpty);
    await tester.pump(const Duration(seconds: 5));
    final items =
        await tester.runAsync(() => lists.getItemsByListOnce(_listId));
    return [for (final i in items!) (i.name, i.quantity, i.unit, i.note)];
  }

  testWidgets(
      'ingredients top up the household\'s own lines, amounts converted '
      'into their units', (tester) async {
    await onList('Zwiebel', 1, canonicalItemId: 'onion', note: 'red ones');
    await onList('Mehl', 1, unit: 'kg', canonicalItemId: 'flour');
    await onList('Butter', 250, unit: 'g', canonicalItemId: 'butter');

    final list = await addRecipe(tester, [
      _ing('Zwiebeln', 2),
      _ing('Weizenmehl', 500, 'g'),
      _ing('Butter', 1, 'EL'),
      _ing('Salz', 0),
    ]);

    expect(
        list,
        unorderedEquals([
          // "2 Zwiebeln" is the household's Zwiebel: one line, its note kept.
          ('Zwiebel', 3.0, '', 'red ones'),
          // 500 g onto 1 kg.
          ('Mehl', 1.5, 'kg', ''),
          // A spoon does not add to grams: the butter is already there.
          ('Butter', 250.0, 'g', ''),
          // Salt with no amount is probably in the cupboard: left unticked.
        ]));
  });

  testWidgets('a line with no amount goes on bare, whatever the servings',
      (tester) async {
    final list = await addRecipe(tester, [_ing('Basilikum', 0)], servings: 4);

    expect(list, [('Basilikum', 1.0, '', 'From recipe: Pasta')]);
  });

  testWidgets('half a recipe rounds eggs up to whole ones', (tester) async {
    final list = await addRecipe(tester, [_ing('Eggs', 3)], servings: 1);

    expect(list, [('Eggs', 2.0, '', 'From recipe: Pasta')]);
  });

  testWidgets('the note names the recipe in the app\'s language',
      (tester) async {
    final list = await addRecipe(tester, [_ing('Basilikum', 1)],
        locale: const Locale('de'), button: 'Zur Liste hinzufügen');

    expect(list, [('Basilikum', 1.0, '', 'Aus dem Rezept: Pasta')]);
  });

  testWidgets(
      'salt with no amount starts unticked with its reason, and one tap '
      'adds it anyway', (tester) async {
    final list = await addRecipe(
      tester,
      [_ing('Salz', 0), _ing('Wasser', 500, 'ml'), _ing('Basilikum', 1)],
      before: () async {
        expect(find.text('Usually in the cupboard'), findsOneWidget);
        // Water is never something to buy.
        expect(find.text('Wasser'), findsNothing);
        await tester.tap(find.bySemanticsLabel('Add Salz to selection'));
        await tester.pump();
      },
    );

    expect(
        list,
        unorderedEquals([
          ('Salz', 1.0, '', 'From recipe: Pasta'),
          ('Basilikum', 1.0, '', 'From recipe: Pasta'),
        ]));
  });

  testWidgets(
      'salt added anyway once starts ticked next time; unticking it '
      'leaves it unticked after that', (tester) async {
    Future<void> shopped() => tester.runAsync(() => db
        .update(db.listItemsTable)
        .write(const ListItemsTableCompanion(checked: drift.Value(true))));
    Future<List<String>> openNames() async => [
          for (final i in (await tester
              .runAsync(() => lists.getItemsByListOnce(_listId)))!)
            if (!i.checked) i.name,
        ];
    final recipe = [_ing('Salz', 0), _ing('Basilikum', 1)];

    await addRecipe(tester, recipe, before: () async {
      await tester.tap(find.bySemanticsLabel('Add Salz to selection'));
      await tester.pump();
    });
    await shopped();

    await addRecipe(tester, recipe, before: () async {
      expect(
          find.bySemanticsLabel('Remove Salz from selection'), findsOneWidget);
      expect(find.text('Usually in the cupboard'), findsOneWidget);
    });
    expect(await openNames(), unorderedEquals(['Salz', 'Basilikum']));
    await shopped();

    await addRecipe(tester, recipe, before: () async {
      await tester.tap(find.bySemanticsLabel('Remove Salz from selection'));
      await tester.pump();
    });
    expect(await openNames(), ['Basilikum']);
    await shopped();

    await addRecipe(tester, recipe, before: () async {
      expect(find.bySemanticsLabel('Add Salz to selection'), findsOneWidget);
    });
  });

  testWidgets('a staple the household buys goes on with "only what\'s missing"',
      (tester) async {
    await addRecipe(tester, [_ing('Pfeffer', 0)], before: () async {
      await tester.tap(find.bySemanticsLabel('Add Pfeffer to selection'));
      await tester.pump();
    });
    await tester.runAsync(() => db.delete(db.listItemsTable).go());

    final list = await addRecipe(tester, [_ing('Pfeffer', 0)],
        button: "Add only what's missing");

    expect(list, [('Pfeffer', 1.0, '', 'From recipe: Pasta')]);
  });

  testWidgets('something bought yesterday starts unticked, with when',
      (tester) async {
    await db.insertPurchaseHistory(PurchaseHistoryTableCompanion.insert(
      id: 'p1',
      groupId: 'g1',
      canonicalItemId: const drift.Value('butter'),
      purchasedAt: DateTime.now().subtract(const Duration(days: 1)),
    ));

    final list = await addRecipe(
      tester,
      [_ing('Butter', 100, 'g'), _ing('Eier', 2)],
      before: () async {
        await pumpUntil(
            tester, () => find.text('Bought yesterday').evaluate().isNotEmpty);
      },
    );

    expect(list, [('Eier', 2.0, '', 'From recipe: Pasta')]);
  });

  testWidgets('servings scale what is added', (tester) async {
    await onList('Mehl', 1, unit: 'kg', canonicalItemId: 'flour');

    final list =
        await addRecipe(tester, [_ing('Weizenmehl', 500, 'g')], servings: 4);

    expect(list, [('Mehl', 2.0, 'kg', '')]);
  });

  testWidgets('a bought line is not topped up: a new line opens',
      (tester) async {
    await onList('Mehl', 1,
        unit: 'kg', canonicalItemId: 'flour', checked: true);

    final list = await addRecipe(tester, [_ing('Weizenmehl', 500, 'g')]);

    expect(
        list,
        unorderedEquals([
          ('Mehl', 1.0, 'kg', ''),
          ('Weizenmehl', 500.0, 'g', 'From recipe: Pasta'),
        ]));
  });

  testWidgets('a line bought before keeps its tick beside the open one',
      (tester) async {
    await onList('Zwiebel', 1, canonicalItemId: 'onion', checked: true);
    await onList('Zwiebel', 1, canonicalItemId: 'onion');

    final list = await addRecipe(tester, [_ing('Zwiebeln', 2)]);

    expect(list, [('Zwiebel', 1.0, '', ''), ('Zwiebel', 3.0, '', '')]);
    final bought =
        (await tester.runAsync(() => lists.getItemsByListOnce(_listId)))!
            .firstWhere((i) => i.quantity == 1);
    expect(bought.checked, isTrue);
  });

  testWidgets('a dozen is twelve', (tester) async {
    await onList('Eier', 6, canonicalItemId: 'egg');

    final list = await addRecipe(tester, [_ing('Eier', 1, 'dozen')]);

    expect(list, [('Eier', 18.0, '', '')]);
  });

  testWidgets('only what is missing: the same grocery item counts as there',
      (tester) async {
    await onList('Zwiebel', 1, canonicalItemId: 'onion');
    await onList('salz', 1, checked: true);

    final list = await addRecipe(
      tester,
      [
        _ing('Zwiebeln', 2),
        _ing('Salz', 1),
        _ing('Basilikum', 0),
        _ing('Pfeffer', 0),
      ],
      button: "Add only what's missing",
    );

    expect(
        list,
        unorderedEquals([
          ('Zwiebel', 1.0, '', ''),
          ('salz', 1.0, '', ''),
          // Ticked off on the last shop: needed again, on a line of its own.
          ('Salz', 1.0, '', 'From recipe: Pasta'),
          // Bare, and pepper is not missing: it is probably at home.
          ('Basilikum', 1.0, '', 'From recipe: Pasta'),
        ]));
  });
}
