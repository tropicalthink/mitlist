import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/moments/pieces/keepsake_note.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart'
    show appDatabaseProvider, sseServiceProvider;
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/presence_provider.dart'
    show boardMembersProvider;
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/meal_plans/meal_plan_screen.dart';
import 'package:mitlist/screens/recipes/cook_mode_screen.dart';
import 'package:mitlist/screens/recipes/recipes_screen.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';

import '../support/fakes.dart' as fakes;

/// Plan 072 wave 3A: the Kitchen, the meal plan's week and the pinwall's
/// keepsake, mid-moment and settled, at 360 wide in en light, en dark and
/// de light. Runs only with `WAVE3A_SHOTS=<dir>`.
final _out = Platform.environment['WAVE3A_SHOTS'];

const _groupId = '11111111-1111-1111-1111-111111111111';
const _me = '22222222-2222-2222-2222-222222222222';

Future<void> _loadFonts() async {
  for (final (family, asset) in [
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('Inter', 'assets/fonts/InterVariable.ttf'),
    ('JetBrains Mono', 'assets/fonts/JetBrainsMono.ttf'),
    ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
  ]) {
    try {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    } catch (_) {}
  }
}

AppDatabase _db() =>
    AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));

Recipe _recipe(String id, String title, {int? cooks, int day = 1}) => Recipe(
    id: id,
    title: title,
    description: '',
    prepTime: 10,
    cookTime: 25,
    servings: 4,
    groupId: _groupId,
    visibility: RecipeVisibility.household,
    createdAt: DateTime.utc(2026, 1, day),
    updatedAt: DateTime.utc(2026, 1, day),
    cookCount: cooks);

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
      recipes.skip(offset).take(limit).toList();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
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
      throw StateError('offline: ${invocation.memberName}');
}

class _MealPlans implements MealPlanService {
  @override
  Future<List<dynamic>> listMealPlansRaw(String groupId,
          {required String from, required String to}) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

class _QuietSse extends SseService {
  _QuietSse() : super(fakes.FakeTokenStore());
  @override
  Stream<SseEvent> get events => const Stream.empty();
  @override
  Future<void> connect(String groupId) async {}
}

void main() {
  final key = GlobalKey();
  late AppLocalizations l10n;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  Future<void> shoot(WidgetTester tester, String name) async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory(_out!).createSync(recursive: true);
      File('$_out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(360 * 2, 800 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockStreamHandler(
      const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
      MockStreamHandler.inline(onListen: (arguments, events) {}),
    );
    messenger.setMockMessageHandler(
        'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
        (_) async =>
            const StandardMessageCodec().encodeMessage(<Object?>[null]));
  }

  Widget app(Widget home, Locale locale, ThemeMode mode) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: MitlistTheme.light,
        darkTheme: MitlistTheme.dark,
        themeMode: mode,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: RepaintBoundary(
          key: key,
          child: Builder(builder: (context) {
            l10n = AppLocalizations.of(context)!;
            return home;
          }),
        ),
      );

  Future<void> frames(WidgetTester tester, int n, [int ms = 100]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(Duration(milliseconds: ms));
    }
  }

  for (final (lang, dark) in const [
    ('en', false),
    ('en', true),
    ('de', false)
  ]) {
    final mode = dark ? ThemeMode.dark : ThemeMode.light;
    final tag = '$lang-${dark ? 'dark' : 'light'}';
    final de = lang == 'de';

    testWidgets('cook mode finished, the 5th time $tag', (tester) async {
      await _loadFonts();
      phone(tester);
      SharedPreferences.setMockInitialValues({'current_group_id': _groupId});
      final db = _db();
      addTearDown(db.close);
      final recipe =
          _recipe('r1', de ? 'Linsensuppe' : 'Lentil soup', cooks: 4);
      final repo =
          RecipeRepository(db: db, remote: _Recipes([recipe]), autoSync: false);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          recipeRepositoryProvider.overrideWith((ref) async => repo),
          cookHouseholdProvider.overrideWith((ref) async => _groupId),
          currentUserIdProvider.overrideWith((ref) async => _me),
          boardMembersProvider.overrideWith((ref, groupId) async => const [
                GroupMemberProfile(
                    userId: _me, displayName: 'Mira Klein', role: 'member'),
              ]),
        ],
        child: app(
            CookModeScreen(
                recipeId: 'r1',
                recipe: recipe,
                ingredients: const [],
                steps: [
                  RecipeStep(
                      id: 's1',
                      recipeId: 'r1',
                      description: de
                          ? 'Zwiebeln anschwitzen, Linsen dazu, 25 Minuten köcheln.'
                          : 'Soften the onions, add the lentils, simmer 25 minutes.',
                      position: 0)
                ],
                servings: 4),
            Locale(lang),
            mode),
      ));
      await frames(tester, 3);
      await tester.tap(find.text(l10n.cookModeStartCooking));
      await frames(tester, 3);
      await tester.tap(find.text(l10n.cookModeFinish));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await frames(tester, 3);
      await shoot(tester, 'cook-finished-mid-$tag');
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await frames(tester, 30);
      await shoot(tester, 'cook-finished-settled-$tag');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    }, skip: _out == null);

    testWidgets('dinners planned to Sunday $tag', (tester) async {
      await _loadFonts();
      phone(tester);
      SharedPreferences.setMockInitialValues({'current_group_id': _groupId});
      final db = _db();
      addTearDown(db.close);
      final at = DateTime.now().subtract(const Duration(days: 300));
      final recipes = [
        for (final title in de
            ? [
                'Linsensuppe',
                'Tacos',
                'Curry',
                'Pizza',
                'Eintopf',
                'Risotto',
                'Ramen'
              ]
            : [
                'Lentil soup',
                'Tacos',
                'Curry',
                'Pizza',
                'Stew',
                'Risotto',
                'Ramen'
              ])
          Recipe.fromJson({
            'id': title.toLowerCase(),
            'title': title,
            'servings': 4,
            'created_at': at.toUtc().toIso8601String(),
            'updated_at': at.toUtc().toIso8601String(),
          }),
      ];
      final recipeRepo = RecipeRepository(db: db, remote: _Recipes(recipes));
      await tester.runAsync(() => recipeRepo.cacheRecipes(recipes));
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_QuietSse()),
          currentUserIdProvider.overrideWith((ref) async => _me),
          mealPlanRepositoryProvider.overrideWith((ref) async =>
              MealPlanRepository(
                  db: db, remote: _MealPlans(), autoSync: false)),
          recipeRepositoryProvider.overrideWith((ref) async => recipeRepo),
        ],
        child: app(const MealPlanScreen(groupId: _groupId), Locale(lang), mode),
      ));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await frames(tester, 10);
      await tester.tap(find.text(l10n.mealPlanFillDinners));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await frames(tester, 3);
      await shoot(tester, 'week-full-mid-$tag');
      await frames(tester, 20);
      await shoot(tester, 'week-full-settled-$tag');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    }, skip: _out == null);

    testWidgets('the kitchen wears in $tag', (tester) async {
      await _loadFonts();
      phone(tester);
      SharedPreferences.setMockInitialValues({'current_group_id': _groupId});
      final db = _db();
      addTearDown(db.close);
      final recipes = [
        _recipe('a', de ? 'Linsensuppe' : 'Lentil soup', cooks: 14, day: 1),
        _recipe('b', 'Curry', cooks: 6, day: 2),
        _recipe('c', de ? 'Ofengemüse' : 'Roast vegetables', cooks: 3, day: 3),
        _recipe('d', 'Ramen', cooks: 1, day: 4),
        _recipe('e', de ? 'Bananenbrot' : 'Banana bread', cooks: 0, day: 5),
      ];
      final server = _Recipes(recipes);
      final repo = RecipeRepository(db: db, remote: server, autoSync: false);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async => _Groups()),
          recipeServiceProviderAsync.overrideWith((ref) async => server),
          recipeRepositoryProvider.overrideWith((ref) async => repo),
          appDatabaseProvider.overrideWithValue(db),
        ],
        child: app(const RecipesScreen(), Locale(lang), mode),
      ));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await frames(tester, 12);
      await shoot(tester, 'recipes-patina-$tag');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    }, skip: _out == null);

    testWidgets('a keepsake on the board $tag', (tester) async {
      await _loadFonts();
      phone(tester);
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(app(
          Builder(
              builder: (context) => Scaffold(
                    body: Center(
                      child: KeepsakeNote(
                        title: de ? 'Lindenstraße 12' : 'Linden Street',
                        text: AppLocalizations.of(context)!.momentKeepsakeMonth,
                        seed: 7,
                        width: 220,
                        removeLabel: AppLocalizations.of(context)!
                            .momentKeepsakeTakeDown,
                        onRemove: () {},
                      ),
                    ),
                  )),
          Locale(lang),
          mode));
      await frames(tester, 3);
      await shoot(tester, 'keepsake-$tag');
    }, skip: _out == null);
  }

  test('the week line says the last day, in each language', () {
    expect(DateFormat.EEEE('de').format(DateTime(2026, 12, 20)), 'Sonntag');
  }, skip: _out == null);
}
