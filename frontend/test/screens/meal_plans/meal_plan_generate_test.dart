// "Shop for this week" on the planner (plans/057 item 1, plans/064): the
// list is worked out on this device from the week and the recipes it
// already has, so the review and the list are there at once with the
// server one second away. The server answers through the app's real Dio
// stack and response cache; times are fake time.

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/list_provider.dart'
    show
        appDatabaseProvider,
        listRepositoryProvider,
        listServiceProviderAsync,
        sseServiceProvider;
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/meal_plans/meal_plan_screen.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/services/outbox_coordinator.dart';
import 'package:mitlist/services/response_cache_interceptor.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../../support/fakes.dart';
import '../../support/frame_clock.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';
const _recipeId = '22222222-2222-2222-2222-000000000001';
const _base = 'https://api.test/api/v1';
const _latency = Duration(milliseconds: 1008);

class _QuietSse extends SseService {
  _QuietSse() : super(FakeTokenStore());

  @override
  Stream<SseEvent> get events => const Stream.empty();

  @override
  Future<void> connect(String groupId) async {}
}

class _MemoryStore implements ResponseCacheStore {
  final rows = <String, CachedResponseBody>{};

  @override
  Future<CachedResponseBody?> read(String key) async => rows[key];

  @override
  Future<void> write(String key, int statusCode, String bodyJson,
      {String? etag}) async {
    rows[key] = CachedResponseBody(
      statusCode: statusCode,
      bodyJson: bodyJson,
      updatedAt: DateTime.now(),
    );
  }
}

/// The API as the Go server answers it: one dinner tonight for four, from a
/// recipe for two.
class _Server implements HttpClientAdapter {
  Duration latency = Duration.zero;

  /// The day of the one planned dinner, from today.
  int mealDay = 0;
  final requests = <String>[];

  Object? _answer(String method, String route) {
    const stamp = '2026-01-01T00:00:00Z';
    Map<String, dynamic> ingredient(String id, String name, String unit) => {
          'id': id,
          'recipe_id': _recipeId,
          'name': name,
          'quantity': 1,
          'unit': unit,
          'raw_text': name,
          'position': 0,
        };
    switch ((method, route)) {
      case ('GET', '/meal-plans'):
        return [
          {
            'id': 'plan-1',
            'group_id': _groupId,
            'date': DateFormat('yyyy-MM-dd')
                .format(DateTime.now().add(Duration(days: mealDay))),
            'slot': 'dinner',
            'recipe_id': _recipeId,
            'servings': 4,
            'created_at': stamp,
            'updated_at': stamp,
          },
        ];
      case ('GET', '/recipes/$_recipeId'):
        return {
          'id': _recipeId,
          'title': 'Rice and beans',
          'servings': 2,
          'created_at': stamp,
          'updated_at': stamp,
        };
      case ('GET', '/recipes/$_recipeId/ingredients'):
        return [
          ingredient('i1', 'Rice', 'cup'),
          // The server sums these as one line; so does the device.
          ingredient('i2', 'rice ', 'Cup'),
          ingredient('i3', 'Black beans', 'can'),
        ];
    }
    return const <Object>[];
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    final route = path.substring(path.indexOf('/api/v1') + 7);
    requests.add('${options.method} $route');
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    return ResponseBody.fromString(
      jsonEncode(_answer(options.method, route)),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// The planner on a tall screen over [server]; resolves the list
  /// repository the screen uses.
  Future<ListRepository Function()> pumpPlanner(
      WidgetTester tester, _Server server) async {
    await tester.binding.setSurfaceSize(const Size(1200, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = _MemoryStore();
    final dio = Dio(BaseOptions(baseUrl: _base))
      ..httpClientAdapter = server
      ..interceptors.add(ResponseCacheInterceptor(store: () => store));
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(() => db.close());
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => const MealPlanScreen(groupId: _groupId),
      ),
      GoRoute(
        path: '/lists/:listId',
        name: 'listDetail',
        builder: (_, state) => Scaffold(
          body: Text('opened ${state.pathParameters['listId']}'),
        ),
      ),
    ]);
    addTearDown(router.dispose);

    late ListRepository lists;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        dioProvider.overrideWithValue(dio),
        appDatabaseProvider.overrideWithValue(db),
        sseServiceProvider.overrideWithValue(_QuietSse()),
        connectivityServiceProvider
            .overrideWithValue(FakeConnectivityService()),
        outboxCoordinatorProvider.overrideWith(
            (ref) => Future<OutboxCoordinator>.error(StateError('no sync'))),
        mealPlanRepositoryProvider.overrideWith((ref) async =>
            MealPlanRepository(
                db: db,
                remote: await ref.read(mealPlanServiceProviderAsync.future),
                autoSync: false)),
        recipeRepositoryProvider.overrideWith((ref) async => RecipeRepository(
            db: db,
            remote: await ref.read(recipeServiceProviderAsync.future),
            autoSync: false)),
        listRepositoryProvider.overrideWith((ref) async => lists =
            ListRepository(
                db: db,
                remote: await ref.read(listServiceProviderAsync.future),
                autoSync: false)),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ));
    return () => lists;
  }

  testWidgets(
      'a first-time person finds "Shop for this week" by its label under a '
      'week with dinner tonight', (tester) async {
    await pumpPlanner(tester, _Server());
    await pumpUntil(
        tester, () => find.text('Rice and beans').evaluate().isNotEmpty);

    expect(find.text('Shop for this week'), findsOneWidget);
    // One way in: no icon-only cart in the app bar.
    expect(find.byTooltip('Generate shopping list'), findsNothing);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('a week with nothing from today on offers no shopping',
      (tester) async {
    await pumpPlanner(tester, _Server()..mealDay = -1);
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('Shop for this week'), findsNothing);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets(
      'two taps put the week on the list from what the device has, with the '
      'server a second away', (tester) async {
    final server = _Server();
    final lists = await pumpPlanner(tester, server);
    // Last visit: the planner showed the week, and the recipe was opened,
    // so its ingredients are saved.
    await pumpUntil(
        tester, () => find.text('Rice and beans').evaluate().isNotEmpty);
    final element = tester.element(find.byType(MealPlanScreen));
    final recipes = await ProviderScope.containerOf(element)
        .read(recipeRepositoryProvider.future);
    await tester.runAsync(() => recipes.loadIngredients(_recipeId));

    server
      ..latency = _latency
      ..requests.clear();
    var taps = 0;
    await tester.tap(find.text('Shop for this week'));
    taps++;
    final reviewMs = await pumpUntil(
        tester, () => find.text('Add 2 items').evaluate().isNotEmpty);
    expect(find.text('2 items into Groceries'), findsOneWidget);
    // The sheet has finished sliding up.
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Add 2 items'));
    taps++;
    final toastMs = await pumpUntil(
        tester, () => find.text('2 added to Groceries').evaluate().isNotEmpty);
    // ignore: avoid_print
    print('064 shop for this week: review in $reviewMs ms, list in '
        '$toastMs ms, $taps taps, requests ${server.requests}');

    expect(server.requests, isEmpty);
    expect(taps, 2);
    final groceries =
        (await tester.runAsync(() => lists().getListsByGroupOnce(_groupId)))!
            .single;
    final items =
        await tester.runAsync(() => lists().getItemsByListOnce(groceries.id));
    expect(
      {for (final i in items!) i.name: (i.quantity, i.unit)},
      {'Rice': (4.0, 'cup'), 'Black beans': (2.0, 'can')},
    );
    // Named in the person's language ("Groceries", "Einkauf"), not
    // "Shopping 2026-10-12".
    expect(groceries.name, 'Groceries');

    // The toast has finished coming in.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Open'));
    await pumpUntil(tester,
        () => find.text('opened ${groceries.id}').evaluate().isNotEmpty);
    await tester.pump(const Duration(seconds: 3));
  });
}
