// "Generate shopping list" on the planner (plans/057 item 1): the list is
// built on this device from the week and the recipes it already has, so it
// opens at once with the server one second away. The server answers through
// the app's real Dio stack and response cache; times are fake time.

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
  Future<void> write(String key, int statusCode, String bodyJson) async {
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
            'date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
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

  testWidgets(
      'generating a shopping list opens it at once from what the device has, '
      'with the server a second away', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final server = _Server();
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
      GoRoute(
          path: '/money',
          name: 'money',
          builder: (_, __) => const Text('money')),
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
    await tester.tap(find.byTooltip('Generate shopping list'));
    final ms = await pumpUntil(
        tester, () => find.textContaining('opened ').evaluate().isNotEmpty);
    // ignore: avoid_print
    print('057 generate shopping list: list open in $ms ms, '
        'requests ${server.requests}');

    // Two frames: the tap, then the list's page.
    expect(ms, lessThanOrEqualTo(32));
    expect(server.requests, isEmpty);
    expect(find.text('Shopping list created with 2 items'), findsOneWidget);

    final listId = find
        .textContaining('opened ')
        .evaluate()
        .map((e) => (e.widget as Text).data!.substring('opened '.length))
        .single;
    final items = await tester.runAsync(() => lists.getItemsByListOnce(listId));
    expect(
      {for (final i in items!) i.name: (i.quantity, i.unit)},
      {'Rice': (4.0, 'cup'), 'Black beans': (2.0, 'can')},
    );
    // Named in the person's language with a readable date, not
    // "Shopping 2026-10-12".
    final list = await tester.runAsync(() => lists.getListOnce(listId));
    expect(list!.name, startsWith('Shopping '));
    expect(list.name, isNot(contains(RegExp(r'\d{4}-\d{2}-\d{2}'))));
    await tester.pump(const Duration(seconds: 3));
  });
}
