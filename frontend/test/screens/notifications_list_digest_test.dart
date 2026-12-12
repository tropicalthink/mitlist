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
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/widgets/app_icon.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';

Map<String, dynamic> _notification(int i,
        {String type = 'chore_assigned', String? title}) =>
    {
      'id': 'n$i',
      'user_id': 'me',
      'group_id': _groupId,
      'type': type,
      'title': title ?? 'Notification $i',
      'body': '',
      'data': type == 'list_items_added_digest'
          ? {'id': 'list-1', 'name': 'Groceries'}
          : <String, dynamic>{},
      'is_read': true,
      'created_at': DateTime.utc(2026, 1, 1)
          .subtract(Duration(minutes: i))
          .toIso8601String(),
    };

/// The inbox API: [first] for the newest page, [older] for the one after.
class _Server implements HttpClientAdapter {
  _Server(this.first, [this.older = const []]);
  final List<Map<String, dynamic>> first;
  final List<Map<String, dynamic>> older;
  int olderPages = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final q = options.uri.queryParameters;
    Object body = const <Object>[];
    if (options.uri.path.endsWith('/notifications')) {
      if (q.containsKey('before_id')) {
        olderPages++;
        body = older;
      } else {
        body = first;
      }
    } else if (options.uri.path.endsWith('/unread-count')) {
      body = {'count': 0};
    }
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

Future<void> _open(WidgetTester tester, _Server server, AppDatabase db,
    {Future<void> Function(AccountRepository account)? before}) async {
  final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
    ..httpClientAdapter = server;
  // Writes stay queued: nothing here drains them.
  final account =
      AccountRepository(db: db, updateMe: (_) async {}, onLocalWrite: () {});
  await before?.call(account);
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
      accountRepositoryProvider.overrideWith((ref) async => account),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const NotificationsScreen(),
    ),
  ));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late AppDatabase db;
  setUp(() {
    db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
  });
  tearDown(() => db.close());

  testWidgets('a list update digest shows the list icon, not the bell',
      (tester) async {
    await _open(
        tester,
        _Server([
          _notification(1, type: 'list_items_added_digest'),
        ]),
        db);

    expect(
        find.byWidgetPredicate(
            (w) => w is AppIcon && w.name == 'shoppingCartOutline'),
        findsOneWidget);
    expect(
        find.byWidgetPredicate((w) => w is AppIcon && w.name == 'bellOutline'),
        findsNothing);
  });

  testWidgets('a full first page with a deletion still queued pages on',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final server = _Server(
      [for (var i = 0; i < 50; i++) _notification(i)],
      [_notification(60, title: 'The oldest one')],
    );
    await _open(tester, server, db,
        before: (account) =>
            account.deleteNotification('n3', wasUnread: false));

    expect(find.text('Notification 3'), findsNothing);
    for (var i = 0; i < 12; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(server.olderPages, 1, reason: 'reading to the end asks for more');
    await tester.scrollUntilVisible(find.text('The oldest one'), 400,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('The oldest one'), findsOneWidget);
  });
}
