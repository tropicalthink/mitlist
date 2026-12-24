import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/screens/recipes/recipes_screen.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/widgets/tab_intro_line.dart';
import 'package:shared_preferences/shared_preferences.dart';

// What a kitchen shows above its recipes grows with it: a few recipes sit
// right under the meal plan; search, filters and cookbooks come once there
// are enough recipes to look for one.

const _groupId = '11111111-1111-1111-1111-111111111111';

final _group = Group(
  id: _groupId,
  name: 'Home',
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

List<Recipe> _recipes(int count) => [
      for (var i = 0; i < count; i++)
        Recipe(
          id: '77777777-7777-7777-7777-77777777770$i',
          title: 'Soup $i',
          description: '',
          prepTime: 10,
          cookTime: 30,
          servings: 4,
          groupId: _groupId,
          createdAt: DateTime.utc(2026, 1, 1 + i),
          updatedAt: DateTime.utc(2026, 1, 1 + i),
        ),
    ];

class _Groups implements GroupService {
  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async =>
      [_group];

  @override
  Future<Group> getGroup(String groupId) async => _group;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _Recipes implements RecipeService {
  _Recipes(this.recipes);
  final List<Recipe> recipes;

  @override
  Future<List<Recipe>> listRecipes({
    int limit = 50,
    int offset = 0,
    String? groupId,
    List<String> tags = const [],
    String? search,
  }) async =>
      recipes
          .where((r) => r.title.contains(search ?? ''))
          .skip(offset)
          .take(limit)
          .toList();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void main() {
  late AppLocalizations l10n;

  setUp(() {
    SharedPreferences.setMockInitialValues({'current_group_id': _groupId});
  });

  Future<void> pump(WidgetTester tester, int recipeCount,
      {List<MealPlan>? week}) async {
    await tester.binding.setSurfaceSize(const Size(500, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          currentUserIdProvider.overrideWith((ref) async => 'me'),
          groupServiceProviderAsync.overrideWith((ref) async => _Groups()),
          recipeServiceProviderAsync
              .overrideWith((ref) async => _Recipes(_recipes(recipeCount))),
          appDatabaseProvider.overrideWithValue(db),
          if (week != null)
            weekMealPlansSummaryProvider(_groupId)
                .overrideWith((ref) async => week),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              l10n = AppLocalizations.of(context)!;
              return const RecipesScreen();
            },
          ),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  testWidgets('a few recipes sit right under the meal plan', (tester) async {
    await pump(tester, 3);

    expect(find.text('Soup 0'), findsOneWidget);
    expect(find.text(l10n.recipeQuickMealPlan), findsOneWidget);
    expect(find.text(l10n.recipeSearchHint), findsNothing);
    expect(find.text(l10n.recipeQuickCookbooks), findsNothing);
    // No "3 recipes" line counting what is plainly on screen.
    expect(
      find.byWidgetPredicate(
          (w) => w is Text && RegExp(r'^\d+ recipes$').hasMatch(w.data ?? '')),
      findsNothing,
    );
  });

  testWidgets('a grown kitchen gets search and cookbooks; a search is counted',
      (tester) async {
    await pump(tester, 8);

    expect(find.text(l10n.recipeSearchHint), findsOneWidget);
    expect(find.text(l10n.recipeQuickCookbooks), findsOneWidget);
    expect(find.text(l10n.recipeCountLabel(8, 8)), findsNothing);

    await tester.enterText(find.byType(TextField), 'Soup 3');
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.text(l10n.recipeCountLabel(1, 8)), findsOneWidget);
  });

  testWidgets(
      "an empty kitchen's first visit: one line and Add recipe, "
      'then the empty state once put away', (tester) async {
    await pump(tester, 0);

    const intro = ValueKey('kitchen-tab-intro');
    expect(find.byKey(intro), findsOneWidget);
    expect(find.text(l10n.tabIntroKitchen), findsOneWidget);
    expect(find.text(l10n.recipeBuildKitchen), findsNothing);
    expect(
      find.descendant(
          of: find.byKey(intro), matching: find.text(l10n.recipeAddRecipe)),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip(l10n.commonNotNow));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.byKey(intro), findsNothing);
    expect(find.text(l10n.recipeBuildKitchen), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getBool(TabIntroStore.key(TabIntro.kitchen, 'me', _groupId)),
      isTrue,
    );
  });

  testWidgets('without a recipe, a week with meals keeps its way in',
      (tester) async {
    final day = DateTime(2026, 1, 1);
    await pump(tester, 0, week: [
      MealPlan(
        id: 'm1',
        groupId: _groupId,
        date: day,
        slot: 'dinner',
        entry: const EatingOut(),
        servings: 2,
        createdAt: day,
        updatedAt: day,
      ),
    ]);
    expect(find.text(l10n.recipeQuickMealPlan), findsOneWidget);
    expect(find.text(l10n.recipeAddRecipe), findsWidgets);
  });

  testWidgets('a kitchen with recipes has no first-visit line', (tester) async {
    await pump(tester, 2);
    expect(find.byKey(const ValueKey('kitchen-tab-intro')), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getBool(TabIntroStore.key(TabIntro.kitchen, 'me', _groupId)),
      isTrue,
    );
  });
}
