import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/account_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show sseServiceProvider;
import 'package:mitlist/repositories/account_repository.dart';
import 'package:mitlist/router.dart'
    show currentGroupIdProvider, CurrentGroupIdNotifier;
import 'package:mitlist/screens/notifications/notifications_screen.dart';
import 'package:mitlist/services/api_client.dart' show dioProvider;
import 'package:mitlist/services/notification_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The inbox kept notifications from a household the person had left, and
// tapping one switched the app into it. A notification of nobody's household
// (the server sends the zero id) switched to a household that does not exist.

const _home = '11111111-1111-1111-1111-111111111111';
const _left = '22222222-2222-2222-2222-222222222222';
const _none = '00000000-0000-0000-0000-000000000000';

Map<String, dynamic> _notification(
  String id,
  String groupId,
  String title,
  DateTime at,
) =>
    {
      'id': id,
      'user_id': 'me',
      'group_id': groupId,
      'type': 'test',
      'title': title,
      'body': '$title, in a few words',
      'data': {'screen': 'householdHub'},
      'is_read': false,
      'created_at': at.toUtc().toIso8601String(),
    };

class _Server implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final now = DateTime.now();
    final body = options.uri.path.endsWith('/notifications')
        ? [
            _notification('n3', _left, 'Old flat news', now),
            _notification('n2', _home, 'Home news', now),
            _notification('n1', _none, 'Welcome', now),
          ]
        : {'count': 3};
    return ResponseBody.fromString(jsonEncode(body), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

class _QuietSse extends SseService {
  @override
  Future<void> connect(String groupId) async {}
  @override
  Stream<SseEvent> get events => const Stream.empty();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({
        'current_group_id': _home,
      }));

  testWidgets(
      'a household you left is not in the inbox, and no tap switches '
      'to a household you are not in', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = _Server();
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const NotificationsScreen()),
      GoRoute(
        path: '/home',
        name: 'home',
        builder: (_, __) => const Text('Home screen'),
      ),
    ]);
    addTearDown(router.dispose);
    final container = ProviderContainer(overrides: [
      dioProvider.overrideWithValue(dio),
      cachedGroupsProvider.overrideWith((ref) async => [
            Group(
              id: _home,
              name: 'Home',
              createdAt: DateTime.utc(2026, 1, 1),
              updatedAt: DateTime.utc(2026, 1, 1),
            ),
          ]),
      currentGroupIdProvider.overrideWith((ref) => CurrentGroupIdNotifier()),
      sseServiceProvider.overrideWithValue(_QuietSse()),
      accountRepositoryProvider.overrideWith((ref) async {
        final notifications = await NotificationService.create(ref);
        return AccountRepository(
          db: db,
          updateMe: (_) async {},
          notifications: notifications,
        );
      }),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(find.text('Home news'), findsOneWidget);
    expect(find.text('Welcome'), findsOneWidget);
    expect(find.text('Old flat news'), findsNothing);

    await tester.tap(find.text('Welcome'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Home screen'), findsOneWidget);
    expect(container.read(currentGroupIdProvider), _home);
  });
}
