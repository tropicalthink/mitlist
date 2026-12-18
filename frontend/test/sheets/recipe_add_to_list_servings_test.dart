// The add-to-list sheet scales the recipe's own amounts from the servings the
// recipe is written for to the servings the person chose, writes them the way
// the recipe page does, and shows each ingredient's picture.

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
import 'package:mitlist/utils/item_glyph.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/item_icon.dart';

import '../support/fakes.dart';
import '../support/frame_clock.dart';

const _listId = 'groceries';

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

  /// The sheet for a recipe written for [recipeServings], opened at
  /// [servings], with the recipe's own [ingredients].
  Future<Finder> open(
    WidgetTester tester,
    List<RecipeIngredient> ingredients, {
    int recipeServings = 4,
    int? servings,
    Locale locale = const Locale('en'),
    Map<String, String> links = const {},
    double width = 800,
  }) async {
    final nav = GlobalKey<NavigatorState>();
    tester.view
      ..physicalSize = Size(width, 2000)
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
        canonicalLinkServiceProvider.overrideWithValue(_Links(db, links)),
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
            recipeTitle: 'Lentil soup',
            recipeServings: recipeServings,
            servings: servings,
            ingredients: ingredients,
          ),
        ),
      ),
    ));
    final sheet = find.byType(RecipeAddToListSheet);
    await pumpUntil(
        tester,
        () => find
            .descendant(of: sheet, matching: find.byType(AppButton))
            .evaluate()
            .isNotEmpty);
    // The page has finished sliding in.
    await tester.pump(const Duration(seconds: 1));
    return sheet;
  }

  testWidgets(
      'opened at 6 for a recipe for 4, it scales the recipe\'s amounts by 1.5',
      (tester) async {
    final sheet = await open(tester, [_ing('red lentils', 200, 'g')],
        recipeServings: 4, servings: 6);

    expect(
        find.descendant(of: sheet, matching: find.text('6')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('300 g')),
        findsOneWidget);

    // Back to the recipe's own 4: its own amount.
    await tester.tap(find.byTooltip('Decrease servings'));
    await tester.pump();
    await tester.tap(find.byTooltip('Decrease servings'));
    await tester.pump();
    expect(find.descendant(of: sheet, matching: find.text('200 g')),
        findsOneWidget);
  });

  testWidgets('what it adds is what it shows for the chosen servings',
      (tester) async {
    await open(tester, [_ing('red lentils', 200, 'g')],
        recipeServings: 4, servings: 6);
    await tester.tap(find.text('Add to list'));
    await pumpUntil(
        tester, () => find.byType(RecipeAddToListSheet).evaluate().isEmpty);
    await tester.pump(const Duration(seconds: 5));
    final items =
        await tester.runAsync(() => lists.getItemsByListOnce(_listId));
    expect([for (final i in items!) (i.name, i.quantity, i.unit)],
        [('red lentils', 300.0, 'g')]);
  });

  testWidgets('a range shows and adds its top end', (tester) async {
    final sheet = await open(
      tester,
      [
        const RecipeIngredient(
            id: 'potatoes',
            recipeId: 'r1',
            name: 'potatoes',
            quantity: 2,
            quantityMax: 3),
      ],
      recipeServings: 2,
      servings: 4,
    );
    expect(find.descendant(of: sheet, matching: find.text('6')),
        findsAtLeastNWidgets(1));
    await tester.tap(find.text('Add to list'));
    await pumpUntil(
        tester, () => find.byType(RecipeAddToListSheet).evaluate().isEmpty);
    await tester.pump(const Duration(seconds: 5));
    final items =
        await tester.runAsync(() => lists.getItemsByListOnce(_listId));
    expect([for (final i in items!) (i.name, i.quantity)], [('potatoes', 6.0)]);
  });

  testWidgets('amounts read the way the recipe page writes them, in German',
      (tester) async {
    final sheet = await open(
      tester,
      [_ing('Milch', 0.5, 'l'), _ing('Zucker', 1 / 3, 'Tasse')],
      recipeServings: 4,
      locale: const Locale('de'),
    );
    expect(find.descendant(of: sheet, matching: find.text('0,5 l')),
        findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.textContaining('⅓')),
        findsOneWidget);
  });

  testWidgets('each ingredient shows its picture, a linked one by its item',
      (tester) async {
    final milk = itemGlyphFor(canonicalItemId: 'milk');
    expect(milk, isNotNull);
    expect(itemGlyphFor(name: 'Hausmarke Frisch'), isNull);
    final sheet = await open(
      tester,
      [_ing('Hausmarke Frisch', 1, 'l'), _ing('red lentils', 200, 'g')],
      links: {'Hausmarke Frisch': 'milk'},
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.descendant(of: sheet, matching: find.byType(ItemIcon)),
        findsNWidgets(2));
    expect(
        find.descendant(
            of: sheet,
            matching: find.byKey(ItemIcon.keyFor(milk!.glyph.emoji))),
        findsOneWidget);
  });

  testWidgets('a row keeps its height at 360 wide in German', (tester) async {
    final sheet = await open(
      tester,
      [_ing('Rote Linsen', 200, 'g')],
      locale: const Locale('de'),
      width: 360,
    );
    expect(tester.takeException(), isNull);
    final name = find.descendant(of: sheet, matching: find.text('Rote Linsen'));
    final amount = find.descendant(of: sheet, matching: find.text('200 g'));
    final icon = find.descendant(of: sheet, matching: find.byType(ItemIcon));
    expect(icon, findsOneWidget);
    // The picture sits within the two lines of words beside it.
    final words = tester.getRect(name).expandToInclude(tester.getRect(amount));
    expect(tester.getSize(icon).height, lessThanOrEqualTo(words.height));
  });
}
