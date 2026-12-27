import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
import 'package:mitlist/services/response_cache_interceptor.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/frame_clock.dart';

const _latency = Duration(seconds: 1);

Map<String, dynamic> _notification(String id, String title) => {
      'id': id,
      'user_id': 'me',
      'group_id': '11111111-1111-1111-1111-111111111111',
      'type': 'chore_assigned',
      'title': title,
      'body': '',
      'data': <String, dynamic>{},
      'is_read': false,
      'created_at': '2026-01-01T12:00:00Z',
    };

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

/// The server, one second away, answering with today's inbox.
class _SlowServer implements HttpClientAdapter {
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    await Future<void>.delayed(_latency);
    return ResponseBody.fromString(
      jsonEncode([
        _notification('n2', 'Ana added milk'),
        _notification('n1', 'Bins are yours this week'),
      ]),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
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
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the inbox paints the page saved last visit, then the fresh one',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final server = _SlowServer();
    final store = _MemoryStore();
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = server
      ..interceptors.add(ResponseCacheInterceptor(store: () => store));
    // Last visit's answer, as the response cache keeps it.
    await store.write(
      'GET https://api.test/api/v1/notifications?limit=50&offset=0',
      200,
      jsonEncode([_notification('n1', 'Bins are yours this week')]),
    );
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        dioProvider.overrideWithValue(dio),
        cachedGroupsProvider.overrideWith(
          (ref) async => [
            Group(
              id: '11111111-1111-1111-1111-111111111111',
              name: 'Test House',
              createdAt: DateTime.utc(2026, 1, 1),
              updatedAt: DateTime.utc(2026, 1, 1),
            ),
          ],
        ),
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
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const NotificationsScreen(),
      ),
    ));

    bool shows(String text) => find.text(text).evaluate().isNotEmpty;
    final savedMs =
        await pumpUntil(tester, () => shows('Bins are yours this week'));
    final freshMs =
        await pumpUntil(tester, () => shows('Ana added milk')) + savedMs;
    // ignore: avoid_print
    print('B2 inbox open: first rows $savedMs ms, fresh page $freshMs ms, '
        '${server.requests} list requests');

    expect(savedMs, lessThanOrEqualTo(16));
    expect(freshMs, lessThanOrEqualTo(_latency.inMilliseconds + 16));
    // What was read is sent, then counted anew.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
  });
}
