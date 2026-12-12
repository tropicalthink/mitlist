import 'dart:convert';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/recipe_models.dart';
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

import '../../support/fakes.dart';

// plans/064: a planned meal counts in the household's history only once it
// was cooked. A meal from today back is marked cooked in one tap; one still
// ahead cannot be.

const _groupId = '11111111-1111-1111-1111-111111111111';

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

/// Tonight's dinner is soup (or the soup's leftovers), tomorrow's is pie.
class _MealPlans implements MealPlanService {
  _MealPlans({this.leftoversTonight = false});

  final bool leftoversTonight;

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
          'servings': 3,
          'created_at': '2026-01-01T00:00:00Z',
          'updated_at': '2026-01-01T00:00:00Z',
        };
    return [
      {
        ...meal('plan-soup', 0, 'soup'),
        if (leftoversTonight) 'kind': 'leftovers',
      },
      meal('plan-pie', 1, 'pie'),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

class _Recipes implements RecipeService {
  @override
  Future<Recipe> getRecipe(String id) async =>
      _recipe(id, id == 'soup' ? 'Soup' : 'Pie');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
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

typedef _Opened = (AppLocalizations, AppDatabase, Future<void> Function());

Future<_Opened> _open(WidgetTester tester,
    {bool leftoversTonight = false}) async {
    await tester.binding.setSurfaceSize(const Size(1200, 4000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    addTearDown(db.close);
    final recipes =
        RecipeRepository(db: db, remote: _Recipes(), autoSync: false);
    await tester.runAsync(() =>
        recipes.cacheRecipes([_recipe('soup', 'Soup'), _recipe('pie', 'Pie')]));

    late AppLocalizations l10n;
    await tester.pumpWidget(ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_QuietSse()),
          mealPlanRepositoryProvider.overrideWith((ref) async =>
              MealPlanRepository(
                  db: db,
                  remote: _MealPlans(leftoversTonight: leftoversTonight),
                  autoSync: false)),
          recipeRepositoryProvider.overrideWith((ref) async => recipes)
        ],
        child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(builder: (context) {
              l10n = AppLocalizations.of(context)!;
              return const MealPlanScreen(groupId: _groupId);
            }))));
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    return (l10n, db, settle);
}

void main() {
  setUp(() {
    _quietPlugins();
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'tonight\'s dinner is marked cooked in one tap, and tomorrow\'s '
      'cannot be', (tester) async {
    final (l10n, db, settle) = await _open(tester);
    await settle();
    expect(find.text('Soup'), findsOneWidget);
    expect(find.text('Pie'), findsOneWidget);

    // Only tonight's meal offers it.
    final mark = find.byTooltip(l10n.mealPlanMarkCooked);
    expect(mark, findsOneWidget);
    expect(tester.getSize(mark).height, greaterThanOrEqualTo(44));

    await tester.tap(mark);
    await settle();
    expect(find.byTooltip(l10n.mealPlanUnmarkCooked), findsOneWidget);
    expect(find.text(l10n.mealPlanCooked), findsOneWidget);

    final ops =
        await tester.runAsync(() => db.getOutboxOpsByType('recordRecipeCook'));
    expect(ops, hasLength(1));
    final cook = (jsonDecode(ops!.single.payloadJson) as Map)['cook'] as Map;
    expect(cook['recipe_id'], 'soup');
    expect(cook['meal_plan_id'], 'plan-soup');
    expect(cook['servings'], 3);

    // Taken back before it was sent: nothing goes out.
    await tester.tap(find.byTooltip(l10n.mealPlanUnmarkCooked));
    await settle();
    expect(find.byTooltip(l10n.mealPlanMarkCooked), findsOneWidget);
    expect(
        await tester.runAsync(() => db.getOutboxOpsByType('recordRecipeCook')),
        isEmpty);
  });

  testWidgets('a leftovers night cooks nothing, so it offers no Cooked',
      (tester) async {
    final (l10n, _, settle) = await _open(tester, leftoversTonight: true);
    await settle();
    expect(find.text('Pie'), findsOneWidget);
    expect(find.byTooltip(l10n.mealPlanMarkCooked), findsNothing);
  });
}
