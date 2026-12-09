import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/list_provider.dart'
    show appDatabaseProvider, sseServiceProvider;
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/screens/meal_plans/meal_plan_screen.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/services/outbox_coordinator.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../../support/fakes.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';

class _QuietSse extends SseService {
  _QuietSse() : super(FakeTokenStore());

  @override
  Stream<SseEvent> get events => const Stream.empty();

  @override
  Future<void> connect(String groupId) async {}
}

/// The API as the Go server answers it: a week with nothing cached, and
/// `POST /meal-plans/generate-shopping-list` returning the list it filled
/// and the items it added (`handlers/meal_plan.go`).
Dio _server() => Dio(BaseOptions(baseUrl: 'https://api.test'))
  ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
    Object? data = const <dynamic>[];
    if (options.path == '/meal-plans/generate-shopping-list') {
      Map<String, dynamic> item(String id, String name) => {
            'id': id,
            'list_id': 'list-7',
            'name': name,
            'quantity': 1,
            'unit': '',
            'checked': false,
            'position': 0,
            'created_at': '2026-01-01T00:00:00Z',
            'updated_at': '2026-01-01T00:00:00Z',
          };
      data = {
        'list': {
          'id': 'list-7',
          'group_id': _groupId,
          'name': 'Groceries',
          'type': 'shopping',
          'created_at': '2026-01-01T00:00:00Z',
          'updated_at': '2026-01-01T00:00:00Z',
        },
        'items': [item('item-1', 'Rice'), item('item-2', 'Beans')],
      };
    }
    handler.resolve(
        Response(requestOptions: options, statusCode: 200, data: data));
  }));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'generating a shopping list online says how many items were added and '
      'opens the list', (tester) async {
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
        // A page of its own, so the snack bar the planner raised shows on it.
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

    await tester.pumpWidget(ProviderScope(
      overrides: [
        dioProvider.overrideWithValue(_server()),
        appDatabaseProvider.overrideWithValue(db),
        sseServiceProvider.overrideWithValue(_QuietSse()),
        connectivityServiceProvider
            .overrideWithValue(FakeConnectivityService()),
        outboxCoordinatorProvider.overrideWith(
            (ref) => Future<OutboxCoordinator>.error(StateError('no sync'))),
        mealPlanRepositoryProvider.overrideWith((ref) async =>
            MealPlanRepository(
                db: db,
                remote: await ref.read(mealPlanServiceProviderAsync.future))),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    await tester.tap(find.byTooltip('Generate shopping list'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('Shopping list created with 2 items'), findsOneWidget);
    expect(find.text('opened list-7'), findsOneWidget);
  });
}
