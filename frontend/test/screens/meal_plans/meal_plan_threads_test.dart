import 'package:clock/clock.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/list_provider.dart'
    show appDatabaseProvider, sseServiceProvider;
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart'
    show serverProvidersAnswerProvider;
import 'package:mitlist/providers/presence_provider.dart'
    show boardMembersProvider;
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/meal_plans/meal_plan_screen.dart';
import 'package:mitlist/screens/meal_plans/meal_thread_marks.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/utils/household_cooks.dart';

import '../../support/fakes.dart';

/// Plan 072, thread 1: lines bought for a planned meal, all ticked, put an
/// ink check on the meal and say so once; the morning after a big cook the
/// plan offers the leftovers for lunch, once. Light, dark, reduced motion.

const _groupId = '11111111-1111-1111-1111-111111111111';
const _me = 'me';

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

Recipe _recipe(String id, String title) => Recipe.fromJson({
      'id': id,
      'title': title,
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-01-01T00:00:00Z',
    });

class _QuietSse extends SseService {
  _QuietSse() : super(FakeTokenStore());

  @override
  Stream<SseEvent> get events => const Stream.empty();

  @override
  Future<void> connect(String groupId) async {}
}

/// Tonight's dinner is soup, tomorrow's is curry.
class _MealPlans implements MealPlanService {
  @override
  Future<List<dynamic>> listMealPlansRaw(
    String groupId, {
    required String from,
    required String to,
  }) async {
    String day(int offset) =>
        DateFormat('yyyy-MM-dd').format(_today().add(Duration(days: offset)));
    Map<String, dynamic> meal(String id, int offset, String recipeId) => {
          'id': id,
          'group_id': _groupId,
          'date': day(offset),
          'slot': 'dinner',
          'recipe_id': recipeId,
          'servings': 2,
          'created_at': '2026-01-01T00:00:00Z',
          'updated_at': '2026-01-01T00:00:00Z',
        };
    return [meal('plan-soup', 0, 'soup'), meal('plan-curry', 1, 'curry')];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

class _Recipes implements RecipeService {
  @override
  Future<Recipe> getRecipe(String id) async =>
      _recipe(id, id == 'soup' ? 'Soup' : 'Curry');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

void _quietPlugins() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockStreamHandler(
      const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
      MockStreamHandler.inline(onListen: (arguments, events) {}));
  FlutterSecureStorage.setMockInitialValues({});
}

/// Curry's three lines on Groceries, [ticked] of them ticked.
Future<void> _curryLines(AppDatabase db, {required int ticked}) async {
  final at = DateTime.utc(2026);
  await db.upsertListsRows([
    ListsTableCompanion(
      id: const drift.Value('l1'),
      groupId: const drift.Value(_groupId),
      name: const drift.Value('Groceries'),
      type: const drift.Value('shopping'),
      createdAt: drift.Value(at),
      updatedAt: drift.Value(at),
    ),
  ]);
  await db.batch((b) {
    for (var i = 0; i < 3; i++) {
      b.insert(
          db.listItemsTable,
          ListItemsTableCompanion(
            id: drift.Value('i$i'),
            listId: const drift.Value('l1'),
            name: drift.Value(['Rice', 'Coconut milk', 'Curry paste'][i]),
            quantity: const drift.Value(1),
            unit: const drift.Value(''),
            checked: drift.Value(i < ticked),
            position: drift.Value(i),
            forMealPlanId: const drift.Value('plan-curry'),
            createdAt: drift.Value(at),
            updatedAt: drift.Value(at),
          ));
    }
  });
}

class MealThreadsPlan {
  late AppLocalizations l10n;
  late AppDatabase db;

  Future<void> open(
    WidgetTester tester, {
    int ticked = 3,
    ThemeMode mode = ThemeMode.light,
    bool reduceMotion = false,
    List<RecipeCook> cooks = const [],
    AppDatabase? reuse,
    Locale? locale,
    Size? size = const Size(400, 1400),
    bool settleNow = true,
    Widget Function(Widget child)? wrap,
  }) async {
    if (size != null) {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
    }
    if (reuse == null) {
      db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
          closeStreamsSynchronously: true));
      addTearDown(db.close);
      await tester.runAsync(() => _curryLines(db, ticked: ticked));
    } else {
      db = reuse;
    }
    final recipes =
        RecipeRepository(db: db, remote: _Recipes(), autoSync: false);
    await tester.runAsync(() => recipes
        .cacheRecipes([_recipe('soup', 'Soup'), _recipe('curry', 'Curry')]));
    await tester.pumpWidget(ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_QuietSse()),
          currentUserIdProvider.overrideWith((ref) async => _me),
          serverProvidersAnswerProvider
              .overrideWith((ref) async => {'meal_plan_entries': true}),
          boardMembersProvider(_groupId).overrideWith((ref) async => const [
                GroupMemberProfile(
                    userId: _me, displayName: 'Me', role: 'member'),
                GroupMemberProfile(
                    userId: 'sam', displayName: 'Sam', role: 'member'),
              ]),
          householdCooksProvider(_groupId).overrideWith(
              (ref) async => HouseholdCooks(groupId: _groupId, cooks: cooks)),
          mealPlanRepositoryProvider.overrideWith((ref) async =>
              MealPlanRepository(
                  db: db, remote: _MealPlans(), autoSync: false)),
          recipeRepositoryProvider.overrideWith((ref) async => recipes),
        ],
        child: MaterialApp(
            theme: MitlistTheme.light,
            darkTheme: MitlistTheme.dark,
            themeMode: mode,
            debugShowCheckedModeBanner: false,
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(builder: (context) {
              l10n = AppLocalizations.of(context)!;
              final screen = MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(disableAnimations: reduceMotion),
                child: const MealPlanScreen(groupId: _groupId),
              );
              return wrap?.call(screen) ?? screen;
            }))));
    if (settleNow) await settle(tester);
  }

  Future<void> settle(WidgetTester tester, [int n = 8]) async {
    for (var i = 0; i < n; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  String allInWords() => l10n.momentMealAllIn(
      DateFormat.EEEE('en').format(_today().add(const Duration(days: 1))),
      'Curry');
}

void main() {
  setUp(() {
    _quietPlugins();
    SharedPreferences.setMockInitialValues({});
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    final tag = mode == ThemeMode.dark ? 'dark' : 'light';
    testWidgets(
        'everything for a meal is in: an ink check and one line '
        '($tag)', (tester) async {
      final semantics = tester.ensureSemantics();
      final plan = MealThreadsPlan();
      await plan.open(tester, mode: mode);
      expect(
          find.byKey(const ValueKey('meal-all-in-plan-curry')), findsOneWidget);
      expect(find.byKey(const ValueKey('meal-all-in-plan-soup')), findsNothing,
          reason: 'the soup has no lines: a thread with no link says nothing');
      expect(find.text(plan.allInWords()), findsOneWidget);
      expect(
          find.byWidgetPredicate((w) =>
              w is Semantics &&
              w.properties.label == plan.l10n.momentMealAllInLabel),
          findsOneWidget);
      await plan.settle(tester, 10);
      expect(SchedulerBinding.instance.hasScheduledFrame, isFalse,
          reason: 'nothing runs at rest');
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  testWidgets('said once: the next visit keeps the check, not the words',
      (tester) async {
    final plan = MealThreadsPlan();
    await plan.open(tester);
    expect(find.text(plan.allInWords()), findsOneWidget);
    final db = plan.db;
    await tester.pumpWidget(const SizedBox());
    await plan.open(tester, reuse: db);
    expect(
        find.byKey(const ValueKey('meal-all-in-plan-curry')), findsOneWidget);
    expect(find.text(plan.allInWords()), findsNothing);
  });

  testWidgets('a line still open: no check, no words', (tester) async {
    final plan = MealThreadsPlan();
    await plan.open(tester, ticked: 2);
    expect(find.byType(MealAllInMark), findsNothing);
    expect(find.text(plan.allInWords()), findsNothing);
  });

  testWidgets('reduced motion: the check and the words at once',
      (tester) async {
    final plan = MealThreadsPlan();
    await plan.open(tester, reduceMotion: true);
    expect(find.byType(MealAllInMark), findsOneWidget);
    expect(find.text(plan.allInWords()), findsOneWidget);
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
  });

  group('leftovers', () {
    RecipeCook cook({int servings = 6}) => RecipeCook(
          id: 'cook-1',
          groupId: _groupId,
          recipeId: 'soup',
          userId: _me,
          cookedAt: _today().subtract(const Duration(hours: 5)),
          servings: servings,
        );
    final morning = Clock.fixed(_today().add(const Duration(hours: 9)));

    testWidgets('the morning after a big cook, offered once', (tester) async {
      await withClock(morning, () async {
        final plan = MealThreadsPlan();
        await plan.open(tester, cooks: [cook()]);
        final text = plan.l10n.momentLeftoversOffer('Soup');
        expect(find.text(text), findsOneWidget);

        await tester.tap(find.text(plan.l10n.momentLeftoversPlan));
        await plan.settle(tester);
        expect(find.text(text), findsNothing);
        final ops = await tester
            .runAsync(() => plan.db.getOutboxOpsByType('createMealPlan'));
        expect(ops, hasLength(1));
        expect(ops!.single.payloadJson, contains('leftovers'));
        expect(ops.single.payloadJson, contains('"lunch"'));

        // Never again for that cook.
        final db = plan.db;
        await tester.pumpWidget(const SizedBox());
        await plan.open(tester, cooks: [cook()], reuse: db);
        expect(find.text(text), findsNothing);
      });
    });

    testWidgets('cooked for the people home: nothing to offer', (tester) async {
      await withClock(morning, () async {
        final plan = MealThreadsPlan();
        await plan.open(tester, cooks: [cook(servings: 2)]);
        expect(find.text(plan.l10n.momentLeftoversOffer('Soup')), findsNothing);
      });
    });
  });
}
