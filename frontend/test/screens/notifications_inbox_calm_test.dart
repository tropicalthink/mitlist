import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/a11y.dart';

// 061: the inbox shows what a person can read and act on, nothing internal.

const _groupId = '11111111-1111-1111-1111-111111111111';

Map<String, dynamic> _row(String id, String type, String title, String body,
        {bool read = true}) =>
    {
      'id': id,
      'user_id': 'me',
      'group_id': _groupId,
      'type': type,
      'title': title,
      'body': body,
      'data': <String, dynamic>{},
      'is_read': read,
      'created_at': DateTime.now()
          .subtract(const Duration(minutes: 5))
          .toUtc()
          .toIso8601String(),
    };

/// A server holding [rows]; it records the deletes it is sent.
class _Server implements HttpClientAdapter {
  _Server(this.rows);

  final List<Map<String, dynamic>> rows;
  final List<String> deleted = [];
  int readAll = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    if (options.method == 'DELETE') {
      deleted.add(path.split('/').last);
      return ResponseBody.fromString('', 204);
    }
    if (path.endsWith('/read-all')) readAll++;
    final Object body =
        path.endsWith('/notifications') ? rows : {'count': rows.length};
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

Future<_Server> _pumpInbox(
  WidgetTester tester,
  List<Map<String, dynamic>> rows,
) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final server = _Server(rows);
  final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
    ..httpClientAdapter = server;
  final db = AppDatabase(drift.DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  ));
  addTearDown(db.close);

  await tester.pumpWidget(ProviderScope(
    overrides: [
      dioProvider.overrideWithValue(dio),
      cachedGroupsProvider.overrideWith((ref) async => [
            Group(
              id: _groupId,
              name: 'Test House',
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
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const NotificationsScreen(),
    ),
  ));
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  return server;
}

void main() {
  testWidgets('a notification with nothing more to say shows only its title',
      (tester) async {
    await _pumpInbox(tester, [
      _row('n1', 'household_renamed', 'Household renamed', ''),
    ]);

    expect(find.text('Household renamed'), findsOneWidget);
    // The type is the server's name for it, never something to read.
    expect(find.textContaining('household_renamed'), findsNothing);
  });

  testWidgets('a swiped-away notification says so and can come back',
      (tester) async {
    final server = await _pumpInbox(tester, [
      _row('n1', 'chore_due', 'Chore due tomorrow', 'Bins out'),
    ]);

    await tester.drag(find.text('Chore due tomorrow'), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('Chore due tomorrow'), findsNothing);
    expect(find.text('Notification removed'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Chore due tomorrow'), findsOneWidget);

    // Undone: nothing reaches the server, even after the toast is gone.
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(server.deleted, isEmpty);
  });

  testWidgets('the Delete key takes a notification away too, with Undo',
      (tester) async {
    await _pumpInbox(tester, [
      _row('n1', 'chore_due', 'Chore due tomorrow', 'Bins out'),
    ]);

    await focusOn(tester, find.text('Chore due tomorrow'));
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(find.text('Chore due tomorrow'), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Chore due tomorrow'), findsOneWidget);
  });

  testWidgets('without Undo, the delete reaches the server', (tester) async {
    final server = await _pumpInbox(tester, [
      _row('n1', 'chore_due', 'Chore due tomorrow', 'Bins out'),
    ]);

    await tester.drag(find.text('Chore due tomorrow'), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(server.deleted, isEmpty);

    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(server.deleted, ['n1']);
    expect(find.text('Chore due tomorrow'), findsNothing);
  });

  testWidgets('opening the inbox reads it; what was new keeps its mark',
      (tester) async {
    final server = await _pumpInbox(tester, [
      _row('n1', 'chore_due', 'Chore due tomorrow', 'Bins out', read: false),
      _row('n2', 'chore_due', 'Chore due today', 'Plants'),
    ]);
    expect(server.readAll, 1);
    expect(find.bySemanticsLabel(RegExp('^Unread')), findsOneWidget);
  });

  testWidgets('what to be told about is one tap from the inbox',
      (tester) async {
    await _pumpInbox(tester, [
      _row('n1', 'chore_due', 'Chore due tomorrow', 'Bins out'),
    ]);

    expect(find.byTooltip('Notification preferences'), findsOneWidget);
  });
}
