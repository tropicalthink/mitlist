import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/sheets/plan_recipe_sheet.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/screens/recipes/recipe_detail_screen.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/item_icon.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fakes.dart';

// The recipe page: a picture before each ingredient, and planning the
// recipe for dinner from its own page (plans/064).

const _id = 'recipe-1';
const _groupId = 'g1';

Recipe _recipeOf(String id, String title) => Recipe(
      id: id,
      title: title,
      description: '',
      prepTime: 10,
      cookTime: 30,
      servings: 4,
      visibility: RecipeVisibility.private,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

final _recipe = _recipeOf(_id, 'Lentil soup');

RecipeIngredient _ing(String id, String name, double quantity, String unit) =>
    RecipeIngredient.fromJson({
      'id': id,
      'recipe_id': _id,
      'name': name,
      'quantity': quantity,
      'unit': unit,
      'raw_text': '',
      'position': 0,
    });

class _Recipes implements RecipeService {
  @override
  Future<Recipe> getRecipe(String id) async => _recipe;

  @override
  Future<List<RecipeIngredient>> getRecipeIngredients(String recipeId) async =>
      [
        _ing('i1', 'Rote Linsen', 200, 'g'),
        _ing('i2', 'Zwiebel', 1, ''),
        _ing('i3', 'Gemüsebrühe', 1, 'l'),
      ];

  @override
  Future<List<RecipeStep>> getRecipeSteps(String recipeId) async => const [
        RecipeStep(
          id: 's1',
          recipeId: _id,
          name: '',
          description: 'Simmer until soft',
          position: 0,
        ),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

String _day(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

/// Tomorrow's dinner is already Pizza; the server is otherwise out of reach,
/// so a new plan stays queued on the device.
class _MealPlans implements MealPlanService {
  @override
  Future<List<dynamic>> listMealPlansRaw(
    String groupId, {
    required String from,
    required String to,
  }) async {
    final tomorrow = _day(_today().add(const Duration(days: 1)));
    return [
      if (tomorrow.compareTo(from) >= 0 && tomorrow.compareTo(to) <= 0)
        {
          'id': 'plan-pizza',
          'group_id': groupId,
          'date': tomorrow,
          'slot': 'dinner',
          'recipe_id': 'pizza',
          'servings': 2,
          'created_at': '2026-01-01T00:00:00Z',
          'updated_at': '2026-01-01T00:00:00Z',
        },
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

class _Page {
  _Page(this.l10n, this.db, this.plans);
  final AppLocalizations l10n;
  final AppDatabase db;
  final MealPlanRepository plans;
}

Future<_Page> _open(
  WidgetTester tester, {
  double width = 500,
  Locale? locale,
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(Size(width, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final db = AppDatabase(drift.DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  ));
  addTearDown(db.close);
  final repo = RecipeRepository(db: db, remote: _Recipes(), autoSync: false);
  await tester.runAsync(() => repo.cacheRecipes([_recipeOf('pizza', 'Pizza')]));
  final lists =
      ListRepository(db: db, remote: FakeListService(), autoSync: false);
  final plans =
      MealPlanRepository(db: db, remote: _MealPlans(), autoSync: false);
  final now = DateTime.utc(2026, 1, 1);
  final router = GoRouter(initialLocation: '/r/$_id', routes: [
    GoRoute(
      path: '/r/:recipeId',
      builder: (_, __) => const RecipeDetailScreen(recipeId: _id),
    ),
  ]);
  addTearDown(router.dispose);

  await tester.pumpWidget(ProviderScope(
    overrides: [
      recipeRepositoryProvider.overrideWith((ref) async => repo),
      appDatabaseProvider.overrideWithValue(db),
      listRepositoryProvider.overrideWith((ref) async => lists),
      mealPlanRepositoryProvider.overrideWith((ref) async => plans),
      cachedGroupsProvider.overrideWith((ref) async => [
            Group(id: _groupId, name: 'Home', createdAt: now, updatedAt: now),
          ]),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  ));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  final l10n = AppLocalizations.of(tester.element(find.text('Lentil soup')))!;
  return _Page(l10n, db, plans);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// This recipe's dinners as the planner would show them for the next week.
Future<List<MealPlan>> _plannedHere(WidgetTester tester, _Page page) async {
  final today = _today();
  final plans = await tester.runAsync(() => page.plans.load(_groupId,
      from: _day(today), to: _day(today.add(const Duration(days: 6)))));
  return [
    for (final p in plans!)
      if (p.cookedRecipeId == _id) p
  ];
}

void main() {
  testWidgets('every ingredient on the page starts with its picture',
      (tester) async {
    await _open(tester);
    expect(find.byType(ItemIcon), findsNWidgets(3));
  });

  testWidgets(
      'an ingredient row keeps its height at 360 wide in German with its '
      'picture', (tester) async {
    await _open(tester, width: 360, locale: const Locale('de'));
    expect(tester.takeException(), isNull);
    final name = find.text('Rote Linsen');
    final icon = find.byType(ItemIcon).first;
    expect(tester.getSize(icon).height,
        lessThanOrEqualTo(tester.getSize(name).height));
  });

  testWidgets(
      'Plan for dinner is a plain labelled control in the page, and Cook '
      'stays the one solid button', (tester) async {
    final page = await _open(tester);
    final plan = find.widgetWithText(AppButton, page.l10n.recipePlanForDinner);
    expect(plan, findsOneWidget);
    expect(
        tester.widget<AppButton>(plan).variant, isNot(AppButtonVariant.solid));
    expect(tester.getSize(plan).height, greaterThanOrEqualTo(44));
    final solid = find.byWidgetPredicate(
        (w) => w is AppButton && w.variant == AppButtonVariant.solid);
    expect(solid, findsOneWidget);
  });

  testWidgets(
      'the plan sheet shows the next seven days, and a planned dinner is '
      'shown, not offered', (tester) async {
    final page = await _open(tester);
    await tester.tap(find.text(page.l10n.recipePlanForDinner));
    await tester.pump();

    final sheet = find.byType(PlanRecipeSheet);
    // The week is there from the first frame, at its final height.
    final height = tester.getSize(sheet).height;
    expect(find.descendant(of: sheet, matching: find.text('Today')),
        findsOneWidget);
    await _settle(tester);
    expect(tester.getSize(sheet).height, height);
    expect(sheet, findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('Today')),
        findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('Tomorrow')),
        findsOneWidget);
    final last = _today().add(const Duration(days: 6));
    expect(
        find.descendant(
            of: sheet, matching: find.text(DateFormat.EEEE('en').format(last))),
        findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('Pizza')),
        findsOneWidget);

    // Tomorrow's dinner is Pizza: tapping it plans nothing.
    await tester
        .tap(find.descendant(of: sheet, matching: find.text('Tomorrow')));
    await _settle(tester);
    expect(find.byType(PlanRecipeSheet), findsOneWidget);
    expect(await _plannedHere(tester, page), isEmpty);
  });

  testWidgets(
      'tapping a free day plans the recipe for dinner at the page\'s servings, '
      'offline, with Undo', (tester) async {
    final page = await _open(tester);
    final more = find.byTooltip(page.l10n.mealPlanMoreServings);
    await tester.tap(more);
    await tester.pump();
    await tester.tap(more);
    await tester.pump();

    await tester.tap(find.text(page.l10n.recipePlanForDinner));
    await _settle(tester);
    await tester.tap(find.descendant(
        of: find.byType(PlanRecipeSheet), matching: find.text('Today')));
    await _settle(tester);

    expect(find.byType(PlanRecipeSheet), findsNothing);
    final planned = await _plannedHere(tester, page);
    expect(planned, hasLength(1));
    expect(_day(planned.single.date), _day(_today()));
    expect(planned.single.slot, 'dinner');
    expect(planned.single.servings, 6);

    final message =
        page.l10n.recipePlannedFor(DateFormat.MMMEd('en').format(_today()));
    expect(find.text(message), findsOneWidget);
    await tester.tap(find.text(page.l10n.commonUndo));
    await _settle(tester);
    expect(await _plannedHere(tester, page), isEmpty);
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('the control and the sheet fit at 360 wide in German',
      (tester) async {
    final page = await _open(tester, width: 360, locale: const Locale('de'));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text(page.l10n.recipePlanForDinner));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(
        find.descendant(
            of: find.byType(PlanRecipeSheet), matching: find.text('Pizza')),
        findsOneWidget);
  });
}
