import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/moments/moment_director.dart';
import 'package:mitlist/providers/list_provider.dart'
    show appDatabaseProvider, sseServiceProvider;
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/meal_plans/meal_plan_screen.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/app_bottom_sheet.dart';

import '../../support/a11y.dart';
import '../../support/fakes.dart';

// plans/064 B: the picker suggests what this household cooks and says why;
// one tap fills the empty dinners and one Undo takes exactly those back.

const _groupId = '11111111-1111-1111-1111-111111111111';
final _ymd = DateFormat('yyyy-MM-dd');

DateTime get _today {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

DateTime _in(int days) =>
    DateTime(_today.year, _today.month, _today.day + days);

Recipe _recipe(String title, {int savedDaysAgo = 300, List<String>? tags}) {
  final at = _in(-savedDaysAgo).toUtc().toIso8601String();
  return Recipe.fromJson({
    'id': title.toLowerCase(),
    'title': title,
    'servings': 4,
    if (tags != null) 'tags': tags,
    'created_at': at,
    'updated_at': at,
  });
}

final _recipes = [
  _recipe('Soup'),
  _recipe('Tacos', savedDaysAgo: 3, tags: ['mexican']),
  _recipe('Curry'),
  _recipe('Pizza'),
  _recipe('Bolognese'),
  _recipe('Stew'),
  _recipe('Salad'),
  _recipe('Ramen'),
  _recipe('Risotto'),
];

Map<String, dynamic> _plan(String recipe, int day, {String? id}) => {
      'id': id ?? 'plan-$recipe-$day',
      'group_id': _groupId,
      'date': _ymd.format(_in(day)),
      'slot': 'dinner',
      'recipe_id': recipe,
      'servings': 3,
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-01-01T00:00:00Z',
    };

/// Bolognese every week and curry every other week, both due today; pizza
/// already planned for the day after tomorrow.
final _server = [
  for (final d in [7, 14, 21, 28]) _plan('bolognese', -d),
  for (final d in [14, 28, 42]) _plan('curry', -d),
  _plan('pizza', 2, id: 'pizza-this-week'),
];

class _QuietSse extends SseService {
  _QuietSse() : super(FakeTokenStore());
  @override
  Stream<SseEvent> get events => const Stream.empty();
  @override
  Future<void> connect(String groupId) async {}
}

class _MealPlans implements MealPlanService {
  @override
  Future<List<dynamic>> listMealPlansRaw(
    String groupId, {
    required String from,
    required String to,
  }) async =>
      [
        for (final p in _server)
          if ((p['date'] as String).compareTo(from) >= 0 &&
              (p['date'] as String).compareTo(to) <= 0)
            p,
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

class _OfflineRecipes implements RecipeService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<AppDatabase> _open(WidgetTester tester,
    {Widget? screen, bool smallGerman = false}) async {
  if (smallGerman) {
    useSmallPhone(tester);
  } else {
    await tester.binding.setSurfaceSize(const Size(1200, 4000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }
  final db = AppDatabase(drift.DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  ));
  addTearDown(() => db.close());
  final recipeRepo = RecipeRepository(db: db, remote: _OfflineRecipes());
  await recipeRepo.cacheRecipes(_recipes);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      sseServiceProvider.overrideWithValue(_QuietSse()),
      mealPlanRepositoryProvider.overrideWith((ref) async =>
          MealPlanRepository(db: db, remote: _MealPlans(), autoSync: false)),
      recipeRepositoryProvider.overrideWith((ref) async => recipeRepo),
    ],
    child: MaterialApp(
      theme: smallGerman ? MitlistTheme.light : null,
      locale: smallGerman ? a11yLocale : null,
      builder: smallGerman ? largeText : null,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: screen ?? const MealPlanScreen(groupId: _groupId),
    ),
  ));
  await _settle(tester);
  return db;
}

/// The meals the device has queued, as the planner will send them.
Future<List<({String day, String recipe})>> _queued(AppDatabase db) async => [
      for (final p in MealPlanRepository.applyPending(
          const [], await MealPlanRepository.pendingChanges(db),
          groupId: _groupId, from: '2000-01-01', to: '2100-01-01'))
        (day: MealPlanRepository.day(p.date), recipe: p.cookedRecipeId!),
    ];

Finder _inSheet(String text) =>
    find.descendant(of: find.byType(AppBottomSheet), matching: find.text(text));

double _topOf(Element e) =>
    (e.renderObject! as RenderBox).localToGlobal(Offset.zero).dy;
double _top(Finder f) => _topOf(f.evaluate().last);
List<double> _tops(Finder f) => [for (final e in f.evaluate()) _topOf(e)];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the picker suggests what the house cooks, and says why',
      (tester) async {
    await _open(tester);
    await tester.tap(find.text('Add meal').first);
    await _settle(tester);

    expect(find.text('Suggested'), findsOneWidget);
    expect(find.text('Usually every week'), findsOneWidget);
    expect(find.text('Usually every 2 weeks'), findsOneWidget);
    expect(find.text('New, not planned yet'), findsOneWidget);
    expect(_top(find.text('Usually every week')),
        lessThan(_top(find.text('Usually every 2 weeks'))));
    // Bolognese is suggested; pizza, already planned this week, is not.
    final suggested = _top(find.text('Suggested'));
    expect(_tops(_inSheet('Bolognese')), contains(greaterThan(suggested)));

    // Leftovers and eating out come first (D-57): the recipes are below.
    await tester.dragUntilVisible(
        find.text('All recipes'),
        find.descendant(
            of: find.byType(AppBottomSheet), matching: find.byType(ListView)),
        const Offset(0, -60));
    await _settle(tester);
    expect(find.text('All recipes'), findsOneWidget);
    final allRecipes = _top(find.text('All recipes'));
    for (final reason in [
      'Usually every week',
      'Usually every 2 weeks',
      'New, not planned yet'
    ]) {
      expect(_tops(find.text(reason)), everyElement(lessThan(allRecipes)));
    }
    expect(_tops(_inSheet('Pizza')), everyElement(greaterThan(allRecipes)));
    expect(_inSheet('Pizza'), findsWidgets);
  });

  testWidgets('leftovers and eating out fit a small German phone',
      (tester) async {
    await _open(tester, smallGerman: true);
    await tester.tap(find.text('Mahlzeit hinzufügen').first);
    await _settle(tester);
    expect(_inSheet('Auswärts essen'), findsOneWidget);
    expect(_inSheet('Reste'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('searching shows matches by tag, without suggestions',
      (tester) async {
    await _open(tester);
    await tester.tap(find.text('Add meal').first);
    await _settle(tester);
    await tester.enterText(find.byType(TextField), 'mexican');
    await _settle(tester);

    expect(find.text('Suggested'), findsNothing);
    expect(find.text('Tacos'), findsOneWidget);
    expect(find.text('Bolognese'), findsNothing);
  });

  testWidgets(
      'Fill empty dinners plans every free evening of the week once each, '
      'and leaves the planned one alone', (tester) async {
    final db = await _open(tester);
    await tester.tap(find.text('Fill empty dinners'));
    await _settle(tester);

    final queued = await _queued(db);
    expect({
      for (final q in queued) q.day
    }, {
      for (var d = 0; d < 7; d++)
        if (d != 2) _ymd.format(_in(d)),
    });
    expect({for (final q in queued) q.recipe}, hasLength(6));
    expect(queued.map((q) => q.recipe), isNot(contains('pizza')));
    // Tonight is the most planned recipe that is due.
    expect(queued.firstWhere((q) => q.day == _ymd.format(_today)).recipe,
        'bolognese');
    // One answer (plan 072): the whole week planned is the week's Closed
    // line, carrying the fill's Undo, and no toast besides it.
    final lastDay = DateFormat.EEEE('en').format(_in(6));
    expect(find.text('Dinners planned to $lastDay.'), findsOneWidget);
    expect(find.text('Planned 6 dinners'), findsNothing);
    expect(find.text('Fill empty dinners'), findsNothing);
  });

  testWidgets(
      'once the week has said so today, a fill answers with its Undo toast '
      'alone', (tester) async {
    SharedPreferences.setMockInitialValues({
      'moment_closed::plan_week:$_groupId:${_ymd.format(_today)}':
          _ymd.format(DateTime.now()),
    });
    await _open(tester);
    // The director reads its budgets from the saved preferences.
    ProviderScope.containerOf(tester.element(find.byType(MealPlanScreen)))
        .read(momentDirectorProvider);
    await _settle(tester);
    await tester.tap(find.text('Fill empty dinners'));
    await _settle(tester);
    expect(find.text('Planned 6 dinners'), findsOneWidget);
    expect(find.textContaining('Dinners planned to'), findsNothing);
  });

  testWidgets('Undo on the week\'s line takes the line away with the dinners',
      (tester) async {
    await _open(tester);
    await tester.tap(find.text('Fill empty dinners'));
    await _settle(tester);
    await tester.tap(find.text('Undo'));
    await _settle(tester);
    expect(find.textContaining('Dinners planned to'), findsNothing);
  });

  testWidgets('Undo takes back exactly the dinners it planned', (tester) async {
    final db = await _open(tester);
    await tester.tap(find.text('Fill empty dinners'));
    await _settle(tester);
    expect(find.text('Bolognese'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await _settle(tester);

    expect(await _queued(db), isEmpty);
    expect(find.text('Bolognese'), findsNothing);
    expect(find.text('Pizza'), findsOneWidget);
  });

  testWidgets('opens on the week of the date it is given', (tester) async {
    final date = _in(10);
    await _open(tester,
        screen: MealPlanScreen(groupId: _groupId, initialDate: date));
    final day = DateFormat.MMMd('en').format;

    expect(find.text(day(_in(7))), findsOneWidget);
    expect(find.text(day(date)), findsOneWidget);
    expect(find.text(day(_in(13))), findsOneWidget);
    expect(find.text(day(_today)), findsNothing);
  });

  testWidgets('asked to add, it opens the recipes for that day',
      (tester) async {
    final date = _in(3);
    await _open(tester,
        screen: MealPlanScreen(
            groupId: _groupId, initialDate: date, addOnOpen: true));

    expect(find.text(DateFormat.MMMMEEEEd('en').format(date)), findsOneWidget);
    expect(find.text('Suggested'), findsOneWidget);
  });

  testWidgets('360 dp, 200 % text, German: the week and the suggestions fit',
      (tester) async {
    await _open(tester, smallGerman: true);
    expect(find.text('Freie Abendessen füllen'), findsOneWidget);
    await expectAccessibleTapTargets(tester);

    await tester.tap(find.text('Mahlzeit hinzufügen').first);
    await _settle(tester);
    expect(find.text('Vorschläge'), findsOneWidget);
    expect(find.text('Meist jede Woche'), findsOneWidget);
  });
}
