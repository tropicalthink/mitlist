// Plan to list on a realistic week (plans/064): seven dinners from recipes
// written the way recipe sites write them, a shopping list that already
// holds milk and onions, and olive oil bought yesterday. The gold lines are
// what a careful person would put on the list by hand. The test prints the
// wrong, missing and duplicate lines and how many lists the tap created.
//
// Run: flutter test test/meals/week_list_eval_test.dart

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/utils/grocery_merge.dart';
import 'package:mitlist/utils/recipe_units.dart';

import '../support/fakes.dart';

const _groupId = 'g1';
const _listId = 'groceries';

class _OfflineMealPlans implements MealPlanService {
  @override
  dynamic noSuchMethod(Invocation i) => throw DioException(
        requestOptions: RequestOptions(path: '/meal-plans'),
        type: DioExceptionType.connectionError,
      );
}

/// One recipe: its servings and its ingredient lines as parsed from the
/// page (name, amount, unit; 0 for no amount).
class _Recipe {
  const _Recipe(this.id, this.title, this.servings, this.lines);
  final String id;
  final String title;
  final int servings;
  final List<(String, double, String)> lines;
}

const _recipes = [
  _Recipe('bolognese', 'Spaghetti bolognese', 4, [
    ('spaghetti', 500, 'g'),
    ('ground beef', 500, 'g'),
    ('onion', 1, ''),
    ('garlic', 2, 'cloves'),
    ('olive oil', 2, 'tbsp'),
    ('chopped tomatoes', 1, 'can'),
    ('salt and pepper', 0, ''),
    ('parmesan', 50, 'g'),
  ]),
  _Recipe('curry', 'Chicken curry', 4, [
    ('chicken thighs', 600, 'g'),
    ('onions', 2, ''),
    ('garlic', 3, 'cloves'),
    ('olive oil', 1, 'tbsp'),
    ('coconut milk', 400, 'ml'),
    ('curry paste', 2, 'tbsp'),
    ('rice', 1.5, 'cups'),
    ('salt', 0, ''),
  ]),
  // Planned at half: two of four.
  _Recipe('shakshuka', 'Shakshuka', 4, [
    ('eggs', 5, ''),
    ('chopped tomatoes', 1, 'can'),
    ('bell pepper', 1, ''),
    ('feta', 100, 'g'),
    ('ground cumin', 1, 'tsp'),
    ('olive oil', 2, 'tbsp'),
    ('salt', 1, 'pinch'),
  ]),
  _Recipe('halloumi', 'Roast vegetables with halloumi', 2, [
    ('halloumi', 250, 'g'),
    ('red onion', 1, ''),
    ('zucchini', 1, ''),
    ('olive oil', 2, 'tbsp'),
    ('salt', 0, ''),
    ('black pepper', 0, ''),
  ]),
  // Planned at half: three of six.
  _Recipe('lentil', 'Red lentil soup', 6, [
    ('onion', 1, ''),
    ('carrots', 2, ''),
    ('red lentils', 250, 'g'),
    ('vegetable stock', 1.5, 'l'),
    ('ground cumin', 1, 'tsp'),
    ('olive oil', 2, 'tbsp'),
    ('water', 500, 'ml'),
    ('salt', 0, ''),
  ]),
  _Recipe('peppers', 'Stuffed peppers', 4, [
    ('bell peppers', 4, ''),
    ('rice', 200, 'g'),
    ('yellow onion', 1, ''),
    ('ground beef', 250, 'g'),
    ('cheddar', 100, 'g'),
    ('salt and pepper', 0, ''),
  ]),
  // Last night's dinner: the visible week starts yesterday.
  _Recipe('tacos', 'Fish tacos', 4, [
    ('white fish', 500, 'g'),
    ('tortillas', 8, ''),
    ('limes', 2, ''),
  ]),
];

/// The visible week, yesterday to five days on, one dinner a day: (days
/// from today, recipe, planned servings).
const _week = [
  (-1, 'tacos', 4),
  (0, 'bolognese', 4),
  (1, 'curry', 4),
  (2, 'shakshuka', 2),
  (3, 'halloumi', 2),
  (4, 'lentil', 3),
  (5, 'peppers', 4),
];

/// The household's grocery items, as its resolver links recipe words.
const _links = {
  'onion': 'onion',
  'onions': 'onion',
  'yellow onion': 'onion',
  'Onions': 'onion',
  'garlic': 'garlic',
  'olive oil': 'olive-oil',
  'eggs': 'egg',
  'bell pepper': 'bell-pepper',
  'bell peppers': 'bell-pepper',
  'rice': 'rice',
  'ground beef': 'ground-beef',
  'chopped tomatoes': 'chopped-tomatoes',
  'ground cumin': 'cumin',
  'salt': 'salt',
  'Milk': 'milk',
};

/// What a careful person would have on the list afterwards: the key a line
/// is known by (grocery id, else name), and its amount and unit, or null
/// where any amount is fine.
const _gold = <String, (double, String)?>{
  'milk': (1, ''),
  // 2 already listed, plus 1 + 2 + 1/2 + 1 for the recipes, rounded up.
  'onion': (7, ''),
  'spaghetti': (500, 'g'),
  'ground-beef': (750, 'g'),
  'garlic': (5, 'clove'),
  // One can and a half: two cans.
  'chopped-tomatoes': (2, 'can'),
  'parmesan': (50, 'g'),
  'chicken thighs': (600, 'g'),
  'coconut milk': (400, 'ml'),
  'curry paste': (2, 'tbsp'),
  // Cups and grams of rice: one line, either amount.
  'rice': null,
  // Half of five: three eggs, not 2.5.
  'egg': (3, ''),
  // Half of one and four: five peppers.
  'bell-pepper': (5, ''),
  'feta': (50, 'g'),
  'cumin': (1, 'tsp'),
  'halloumi': (250, 'g'),
  'red onion': (1, ''),
  'zucchini': (1, ''),
  'carrots': (1, ''),
  'red lentils': (125, 'g'),
  'vegetable stock': (0.75, 'l'),
  'cheddar': (100, 'g'),
};

/// The household's shopping state after the tap, against [_gold].
class _Score {
  final wrong = <String>[];
  final missing = <String>[];
  final duplicates = <String>[];
  int listsCreated = 0;

  @override
  String toString() => 'wrong ${wrong.length} $wrong\n'
      'missing ${missing.length} $missing\n'
      'duplicates ${duplicates.length} $duplicates\n'
      'lists created $listsCreated';
}

String _key(ListItem item) => item.canonicalItemId ?? groceryNameKey(item.name);

String _unitCode(String unit) => ingredientUnit(unit)?.code ?? unit;

/// Scores every open line on the household's open shopping lists: a line
/// [_gold] does not want, or with the wrong amount, is wrong; a thing on
/// more than one line is a duplicate.
_Score _score(List<ListItem> open, int listsCreated) {
  final score = _Score()..listsCreated = listsCreated;
  final byKey = <String, List<ListItem>>{};
  for (final item in open) {
    (byKey[_key(item)] ??= []).add(item);
  }
  for (final MapEntry(:key, :value) in byKey.entries) {
    final line = value
        .map((i) => '${i.name} ${i.quantity} ${i.unit}'.trim())
        .join(' + ');
    if (!_gold.containsKey(key)) {
      score.wrong.add(line);
      continue;
    }
    if (value.length > 1) score.duplicates.add(line);
    final want = _gold[key];
    if (want == null || value.length > 1) continue;
    final (amount, unit) = want;
    final item = value.single;
    if ((item.quantity - amount).abs() > 0.01 ||
        _unitCode(item.unit) != _unitCode(unit)) {
      score.wrong.add('$line (want $amount $unit)'.trim());
    }
  }
  for (final key in _gold.keys) {
    if (!byKey.containsKey(key)) score.missing.add(key);
  }
  return score;
}

void main() {
  late AppDatabase db;
  late ListRepository lists;
  late MealPlanRepository meals;
  final today = DateTime.now();
  final day = DateFormat('yyyy-MM-dd');
  DateTime at(int offset) =>
      DateTime(today.year, today.month, today.day + offset);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    lists = ListRepository(
        db: db, remote: OfflineItemsListService(), autoSync: false);
    meals = MealPlanRepository(
        db: db, remote: _OfflineMealPlans(), autoSync: false);

    final stamp = at(-3);
    await db.into(db.listsTable).insert(ListsTableCompanion.insert(
          id: _listId,
          groupId: _groupId,
          name: 'Groceries',
          type: 'shopping',
          createdAt: stamp,
          updatedAt: stamp,
        ));
    var position = 0;
    for (final (name, quantity) in [('Milk', 1.0), ('Onions', 2.0)]) {
      await db.upsertListItemsRows([
        ListItemsTableCompanion(
          id: drift.Value('item-$position'),
          listId: const drift.Value(_listId),
          name: drift.Value(name),
          quantity: drift.Value(quantity),
          unit: const drift.Value(''),
          checked: const drift.Value(false),
          position: drift.Value(position++),
          canonicalItemId: drift.Value(_links[name]),
          createdAt: drift.Value(stamp),
          updatedAt: drift.Value(stamp),
        ),
      ]);
    }
    await db.insertPurchaseHistory(PurchaseHistoryTableCompanion.insert(
      id: 'p1',
      groupId: _groupId,
      canonicalItemId: const drift.Value('olive-oil'),
      purchasedAt: today.subtract(const Duration(days: 1)),
    ));
    for (final (offset, recipeId, servings) in _week) {
      await meals.createOfflineFirst(CreateMealPlanRequest(
        groupId: _groupId,
        date: day.format(at(offset)),
        entry: RecipeMeal(recipeId),
        servings: servings,
      ));
    }
  });

  tearDown(() => db.close());

  Recipe recipe(String id) {
    final r = _recipes.firstWhere((r) => r.id == id);
    return Recipe(
      id: r.id,
      title: r.title,
      description: '',
      prepTime: 0,
      cookTime: 0,
      servings: r.servings,
      createdAt: today,
      updatedAt: today,
    );
  }

  List<RecipeIngredient> ingredients(String id) => [
        for (final (i, (name, quantity, unit))
            in _recipes.firstWhere((r) => r.id == id).lines.indexed)
          RecipeIngredient(
            id: '$id-$i',
            recipeId: id,
            name: name,
            quantity: quantity,
            unit: unit,
            rawText: name,
            position: i,
          ),
      ];

  Future<List<ListItem>> openShopping() async {
    final open = <ListItem>[];
    for (final list in await lists.getListsByGroupOnce(_groupId)) {
      if (list.type != 'shopping' || list.isArchived) continue;
      open.addAll(
          (await lists.getItemsByListOnce(list.id)).where((i) => !i.checked));
    }
    return open;
  }

  /// Taps "Shop for this week" on the week from yesterday to five days on
  /// and scores the household's open shopping lines.
  Future<(_Score, MealPlanShoppingDraft)> shopTheWeek() async {
    final listsBefore = (await lists.getListsByGroupOnce(_groupId)).length;

    final draft = await meals.planShoppingList(
      groupId: _groupId,
      from: day.format(at(-1)),
      to: day.format(at(5)),
      now: today,
      lists: lists,
      recipeOf: (id) async => recipe(id),
      ingredientsOf: (id) async => ingredients(id),
      linkName: (name) async => _links[name],
    );
    await meals.addShoppingList(draft, lists: lists, newListName: 'Groceries');

    final listsCreated =
        (await lists.getListsByGroupOnce(_groupId)).length - listsBefore;
    return (_score(await openShopping(), listsCreated), draft);
  }

  Future<void> plan(int offset, String slot, MealEntry entry) =>
      meals.createOfflineFirst(CreateMealPlanRequest(
        groupId: _groupId,
        date: day.format(at(offset)),
        slot: slot,
        entry: entry,
        servings: 4,
      ));

  test('a planned week becomes the list a careful person would write',
      () async {
    final (score, draft) = await shopTheWeek();
    final probablyHave = [
      for (final p in draft.plan.probablyHave) p.line.name,
    ];
    // ignore: avoid_print
    print('064 week list eval\n$score\nprobably have $probablyHave');

    expect(score.wrong, isEmpty);
    expect(score.missing, isEmpty);
    expect(score.duplicates, isEmpty);
    expect(score.listsCreated, 0);
    expect(
        probablyHave,
        unorderedEquals(
            ['olive oil', 'salt and pepper', 'salt', 'black pepper']));
  });

  // D-57: the same week with the curry's leftovers for lunch the day after
  // and a lunch out: neither adds a line, so the list is the same.
  test('leftovers and eating out add nothing to the week\'s list', () async {
    await plan(2, 'lunch', const Leftovers(recipeId: 'curry'));
    await plan(4, 'lunch', const EatingOut(note: "at Mira's"));

    final (score, _) = await shopTheWeek();
    // ignore: avoid_print
    print('064 week list eval, leftovers and eating out\n$score');

    expect(score.wrong, isEmpty);
    expect(score.missing, isEmpty);
    expect(score.duplicates, isEmpty);
  });

  // The control: before D-57 the only way to write down that lunch was to
  // plan the curry again, which shops for it twice. The eval sees that.
  test('control: leftovers planned as the recipe again are wrong lines',
      () async {
    await plan(2, 'lunch', const RecipeMeal('curry'));

    final (score, _) = await shopTheWeek();
    // ignore: avoid_print
    print('064 week list eval, curry planned again\n$score');

    expect(score.wrong, isNotEmpty);
  });
}
