import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/presence_provider.dart'
    show boardMembersProvider;
import 'package:mitlist/providers/list_provider.dart'
    show appDatabaseProvider, sseServiceProvider;
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/recipes/cook_mode_screen.dart';
import 'package:mitlist/screens/recipes/recipe_detail_screen.dart';
import 'package:mitlist/screens/recipes/recipes_screen.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

// plans/064: what the household cooked, where a person meets it. Finishing
// cook mode records the cook with one toast and Undo; the recipe page says
// how often and when last; the kitchen sorts by it and names favourites.

const _groupId = '11111111-1111-1111-1111-111111111111';

AppDatabase _memoryDb() =>
    AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));

Recipe _recipe(
  String id,
  String title, {
  int? cookCount,
  DateTime? last,
  int day = 1,
}) =>
    Recipe(
        id: id,
        title: title,
        description: '',
        prepTime: 10,
        cookTime: 20,
        servings: 4,
        groupId: _groupId,
        visibility: RecipeVisibility.household,
        createdAt: DateTime.utc(2026, 1, day),
        updatedAt: DateTime.utc(2026, 1, day),
        cookCount: cookCount,
        lastCookedAt: last);

/// A server with these recipes and no cooked history to read back (its
/// list is unreachable), so the device's own cooks are what shows.
class _Server implements RecipeService {
  _Server(this.recipes);
  final List<Recipe> recipes;

  @override
  Future<List<Recipe>> listRecipes({
    int limit = 50,
    int offset = 0,
    String? groupId,
    List<String> tags = const [],
    String? search,
  }) async =>
      recipes.skip(offset).take(limit).toList();

  @override
  Future<Recipe> getRecipe(String id) async =>
      recipes.firstWhere((r) => r.id == id);

  @override
  Future<List<RecipeIngredient>> getRecipeIngredients(String id) async =>
      const [];

  @override
  Future<List<RecipeStep>> getRecipeSteps(String id) async => const [
        RecipeStep(id: 's1', recipeId: 'r1', description: 'Simmer', position: 0)
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _NoMealPlans implements MealPlanService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _Sse extends SseService {
  final events_ = StreamController<SseEvent>.broadcast();
  @override
  Stream<SseEvent> get events => events_.stream;
  @override
  void dispose() => events_.close();
}

class _Groups implements GroupService {
  final _group = Group(
      id: _groupId,
      name: 'Home',
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1));

  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async =>
      [_group];

  @override
  Future<Group> getGroup(String groupId) async => _group;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

/// A repository whose cook write fails, as a broken local store would.
class _FailingCookRepo extends RecipeRepository {
  _FailingCookRepo(AppDatabase db, RecipeService remote)
      : super(db: db, remote: remote, autoSync: false);

  @override
  Future<RecipeCook> recordCookOfflineFirst({
    required String groupId,
    required String recipeId,
    String? id,
    DateTime? cookedAt,
    int? servings,
    String? mealPlanId,
  }) =>
      Future<Never>.error(StateError('local store refused the cook'));
}

/// The finished page draws the cook's mark in their ink: who they are and
/// the household's roster, answered here instead of over the network.
final _cookFinish = [
  mealPlanRepositoryProvider
      .overrideWith((ref) async => throw StateError('no plan here')),
  currentUserIdProvider.overrideWith((ref) async => 'me'),
  boardMembersProvider
      .overrideWith((ref, groupId) async => const <GroupMemberProfile>[]),
];

/// The dated cooked mark's words, empty while there is none.
String _markDate(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('cook-finished-date'))).data!;

/// The queued cooks, as the outbox would send them.
Future<List<Map<String, dynamic>>> _queued(
    WidgetTester tester, AppDatabase db, String type) async {
  final ops = await tester.runAsync(() => db.getOutboxOpsByType(type));
  return [
    for (final op in ops!)
      ((jsonDecode(op.payloadJson) as Map)['cook'] as Map)
          .cast<String, dynamic>()
  ];
}

/// The platform plugins these screens touch, answered quietly.
void _quietPlugins() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockStreamHandler(
      const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
      MockStreamHandler.inline(onListen: (arguments, events) {}));
  messenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (_) async => const StandardMessageCodec().encodeMessage(<Object?>[null]));
  FlutterSecureStorage.setMockInitialValues({});
}

void main() {
  setUp(() {
    _quietPlugins();
    SharedPreferences.setMockInitialValues({'current_group_id': _groupId});
  });

  testWidgets(
      'finishing cook mode records the cook once, with the servings cooked '
      'and the planned meal, and Undo takes it back', (tester) async {
    final db = _memoryDb();
    addTearDown(db.close);
    final server = _Server([_recipe('r1', 'Lentil soup')]);
    final repo = RecipeRepository(db: db, remote: server, autoSync: false);
    late AppLocalizations l10n;
    await tester.pumpWidget(ProviderScope(
        overrides: [
          recipeRepositoryProvider.overrideWith((ref) async => repo),
          cookHouseholdProvider.overrideWith((ref) async => _groupId),
          ..._cookFinish,
        ],
        child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(builder: (context) {
              l10n = AppLocalizations.of(context)!;
              return CookModeScreen(
                  recipeId: 'r1',
                  recipe: server.recipes.single,
                  ingredients: const [],
                  steps: const [
                    RecipeStep(
                        id: 's1',
                        recipeId: 'r1',
                        description: 'Simmer',
                        position: 0)
                  ],
                  servings: 3,
                  mealPlanId: 'meal-7');
            }))));
    await tester.tap(find.text(l10n.cookModeStartCooking));
    await tester.pump();
    await tester.tap(find.text(l10n.cookModeFinish));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await _settle(tester);

    // The recipe's cooked mark, dated, and its Undo on the page: no toast.
    expect(_markDate(tester), startsWith(l10n.momentCookedOn('').trim()));
    expect(find.text(l10n.cookModeRecordedCooked), findsNothing);
    final cooks = await _queued(tester, db, 'recordRecipeCook');
    expect(cooks, hasLength(1));
    expect(cooks.single['recipe_id'], 'r1');
    expect(cooks.single['servings'], 3);
    expect(cooks.single['meal_plan_id'], 'meal-7');
    expect(cooks.single['group_id'], _groupId);

    await tester.tap(find.text(l10n.commonUndo));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await _settle(tester);
    expect(await _queued(tester, db, 'recordRecipeCook'), isEmpty);
    expect(await _queued(tester, db, 'deleteRecipeCook'), isEmpty);
    // Taken back: the date goes and Undo with it.
    expect(_markDate(tester), isEmpty);
    expect(find.text(l10n.commonUndo), findsNothing);
  });

  testWidgets(
      'a recipe planned for today and cooked from the kitchen is that meal, '
      'once', (tester) async {
    final db = _memoryDb();
    addTearDown(db.close);
    final server = _Server([_recipe('r1', 'Lentil soup')]);
    final repo = RecipeRepository(db: db, remote: server, autoSync: false);
    final now = DateTime.now();
    String day(int offset) => DateTime(now.year, now.month, now.day + offset)
        .toIso8601String()
        .substring(0, 10);
    await tester.runAsync(() => db.upsertMealPlanRange(
          groupId: _groupId,
          rangeKey: 'week',
          plansJson: jsonEncode([
            for (final (id, date) in [('meal-y', day(-1)), ('meal-t', day(0))])
              {
                'id': id,
                'group_id': _groupId,
                'recipe_id': 'r1',
                'date': date,
                'slot': 'dinner',
                'servings': 4,
                'created_at': '2026-10-01T00:00:00Z',
                'updated_at': '2026-10-01T00:00:00Z',
              },
          ]),
        ));
    Future<void> cook(int time) async {
      late AppLocalizations l10n;
      await tester.pumpWidget(ProviderScope(
          key: ValueKey(time),
          overrides: [
            recipeRepositoryProvider.overrideWith((ref) async => repo),
            mealPlanRepositoryProvider.overrideWith((ref) async =>
                MealPlanRepository(db: db, remote: _NoMealPlans())),
            sseServiceProvider.overrideWithValue(_Sse()),
            cookHouseholdProvider.overrideWith((ref) async => _groupId),
            currentUserIdProvider.overrideWith((ref) async => 'me'),
            boardMembersProvider.overrideWith(
                (ref, groupId) async => const <GroupMemberProfile>[]),
          ],
          child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Builder(builder: (context) {
                l10n = AppLocalizations.of(context)!;
                return CookModeScreen(
                    recipeId: 'r1',
                    recipe: server.recipes.single,
                    ingredients: const [],
                    steps: const [
                      RecipeStep(
                          id: 's1',
                          recipeId: 'r1',
                          description: 'Simmer',
                          position: 0)
                    ]);
              }))));
      await tester.tap(find.text(l10n.cookModeStartCooking));
      await tester.pump();
      await tester.tap(find.text(l10n.cookModeFinish));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    await cook(1);
    expect([
      for (final c in await _queued(tester, db, 'recordRecipeCook'))
        c['meal_plan_id']
    ], [
      'meal-t'
    ]);
    // Cooked again the same day: another cook, not the planned meal twice.
    await cook(2);
    expect([
      for (final c in await _queued(tester, db, 'recordRecipeCook'))
        c['meal_plan_id']
    ], unorderedEquals(['meal-t', null]));
  });

  for (final (count, said) in [
    (0, 'First time anyone made this here.'),
    (4, 'Cooked here for the 5th time.'),
    (5, null),
    (null, null),
  ]) {
    testWidgets(
        'finishing says what the house remembers only when the count is '
        'known: ${count ?? 'unknown'} before', (tester) async {
      final db = _memoryDb();
      addTearDown(db.close);
      final server = _Server([_recipe('r1', 'Lentil soup', cookCount: count)]);
      final repo = RecipeRepository(db: db, remote: server, autoSync: false);
      await tester.pumpWidget(ProviderScope(
          overrides: [
            recipeRepositoryProvider.overrideWith((ref) async => repo),
            cookHouseholdProvider.overrideWith((ref) async => _groupId),
            ..._cookFinish,
          ],
          child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: CookModeScreen(
                  recipeId: 'r1',
                  recipe: server.recipes.single,
                  ingredients: const [],
                  steps: const [
                    RecipeStep(
                        id: 's1',
                        recipeId: 'r1',
                        description: 'Simmer',
                        position: 0)
                  ],
                  servings: 2))));
      await tester.tap(find.text('Start cooking'));
      await tester.pump();
      await tester.tap(find.text('Finish'));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await _settle(tester);
      final memory = find.byKey(const ValueKey('cook-finished-memory'));
      if (said == null) {
        expect(memory, findsNothing);
      } else {
        expect(tester.widget<Text>(memory).data, said);
      }
    });
  }

  testWidgets('a cook that does not save says so, and cooking still ends',
      (tester) async {
    final db = _memoryDb();
    addTearDown(db.close);
    final server = _Server([_recipe('r1', 'Lentil soup')]);
    final repo = _FailingCookRepo(db, server);
    late AppLocalizations l10n;
    await tester.pumpWidget(ProviderScope(
        overrides: [
          recipeRepositoryProvider.overrideWith((ref) async => repo),
          cookHouseholdProvider.overrideWith((ref) async => _groupId),
          ..._cookFinish,
        ],
        child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(builder: (context) {
              l10n = AppLocalizations.of(context)!;
              return CookModeScreen(
                  recipeId: 'r1',
                  recipe: server.recipes.single,
                  ingredients: const [],
                  steps: const [
                    RecipeStep(
                        id: 's1',
                        recipeId: 'r1',
                        description: 'Simmer',
                        position: 0)
                  ],
                  servings: 3,
                  mealPlanId: 'meal-7');
            }))));
    await tester.tap(find.text(l10n.cookModeStartCooking));
    await tester.pump();
    await tester.tap(find.text(l10n.cookModeFinish));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await _settle(tester);

    expect(find.text(l10n.cookModeCouldNotRecord), findsOneWidget);
    expect(find.text(l10n.cookModeRecordedCooked), findsNothing);
  });

  Future<AppLocalizations> openRecipe(
    WidgetTester tester,
    Recipe recipe, {
    Locale? locale,
    double width = 500,
    List<Recipe>? server,
    SseService? sse,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = _memoryDb();
    addTearDown(db.close);
    final repo = RecipeRepository(
        db: db, remote: _Server(server ?? [recipe]), autoSync: false);
    late AppLocalizations l10n;
    await tester.pumpWidget(ProviderScope(
        overrides: [
          recipeRepositoryProvider.overrideWith((ref) async => repo),
          appDatabaseProvider.overrideWithValue(db),
          cookHouseholdProvider.overrideWith((ref) async => _groupId),
          if (sse != null) sseServiceProvider.overrideWithValue(sse),
          ..._cookFinish,
        ],
        child: MaterialApp(
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(builder: (context) {
              l10n = AppLocalizations.of(context)!;
              return RecipeDetailScreen(recipeId: recipe.id);
            }))));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await _settle(tester);
    return l10n;
  }

  testWidgets('the recipe page says how often it was cooked and when last',
      (tester) async {
    final twelveDaysAgo = DateTime.now().subtract(const Duration(days: 12));
    await openRecipe(tester,
        _recipe('r1', 'Lentil soup', cookCount: 4, last: twelveDaysAgo));
    expect(find.text('Cooked 4 times · last 12 days ago'), findsOneWidget);
  });

  testWidgets('a housemate cooking it counts on the open recipe page',
      (tester) async {
    final sse = _Sse();
    final server = [
      _recipe('r1', 'Lentil soup', cookCount: 1, last: DateTime.now())
    ];
    await openRecipe(tester, server.single, server: server, sse: sse);
    expect(find.text('Cooked once · today'), findsOneWidget);

    server[0] =
        _recipe('r1', 'Lentil soup', cookCount: 2, last: DateTime.now());
    sse.events_.add(const SseEvent(
        type: 'recipe:cooked',
        groupId: _groupId,
        payload: {'recipe_id': 'r1'}));
    await tester.pump(const Duration(milliseconds: 300));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await _settle(tester);
    expect(find.text('Cooked 2 times · last today'), findsOneWidget);
  });

  testWidgets('a recipe never cooked says nothing about it', (tester) async {
    await openRecipe(tester, _recipe('r1', 'Lentil soup', cookCount: 0));
    expect(find.textContaining('Cooked'), findsNothing);
  });

  testWidgets('the cooked line fits German at 360 wide', (tester) async {
    final l10n = await openRecipe(
        tester,
        _recipe('r1', 'Linsensuppe',
            cookCount: 12,
            last: DateTime.now().subtract(const Duration(days: 40))),
        locale: const Locale('de'),
        width: 360);
    expect(tester.takeException(), isNull);
    expect(find.text('12-mal gekocht · zuletzt vor 5 Wochen'), findsOneWidget);
    expect(l10n.localeName, 'de');
  });

  testWidgets(
      'the kitchen sorts by most cooked and names the household favourites',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(500, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = _memoryDb();
    addTearDown(db.close);
    final now = DateTime.now();
    final recipes = [
      for (var i = 0; i < 6; i++) _recipe('new-$i', 'Rarely $i', day: 20 + i),
      _recipe('pasta', 'Pasta', cookCount: 2, day: 2),
      _recipe('curry', 'Curry', cookCount: 9, day: 1)
    ];
    final repo =
        RecipeRepository(db: db, remote: _Server(recipes), autoSync: false);
    // Three cooks of curry in the last weeks, recorded on this device.
    for (final days in [3, 10, 17]) {
      await tester.runAsync(() => repo.recordCookOfflineFirst(
          groupId: _groupId,
          recipeId: 'curry',
          cookedAt: now.subtract(Duration(days: days))));
    }
    late AppLocalizations l10n;
    await tester.pumpWidget(ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async => _Groups()),
          recipeServiceProviderAsync
              .overrideWith((ref) async => _Server(recipes)),
          recipeRepositoryProvider.overrideWith((ref) async => repo),
          appDatabaseProvider.overrideWithValue(db)
        ],
        child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(builder: (context) {
              l10n = AppLocalizations.of(context)!;
              return const RecipesScreen();
            }))));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await _settle(tester);

    // Curry: cooked 9 times on the server and 3 more here, 3 lately.
    expect(find.textContaining(l10n.recipeFavourite), findsOneWidget);

    await tester.tap(find.text(l10n.recipeSortChip(l10n.recipeSortNewest)));
    await _settle(tester);
    await tester.tap(find.text(l10n.recipeSortMostCooked));
    await _settle(tester);

    double top(String title) => tester.getTopLeft(find.text(title)).dy;
    expect(top('Curry'), lessThan(top('Pasta')));
    expect(top('Pasta'), lessThan(top('Rarely 5')));
    expect(find.textContaining(l10n.recipeCookedCount(12)), findsOneWidget);
  });
}
