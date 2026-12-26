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
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/providers/finance_provider.dart';

// plans/051 finding 17: what needs an answer leads the inbox, and a run of
// updates to one list reads as one row.

const _groupId = '11111111-1111-1111-1111-111111111111';

Map<String, dynamic> _listUpdate(String id, String actor, DateTime at) => {
      'id': id,
      'user_id': 'me',
      'group_id': _groupId,
      'type': 'list_items_added_digest',
      'title': 'Hardware store updated',
      'body': '$actor added something to Hardware store.',
      'data': {
        'id': 'list-hw',
        'actor_name': actor,
        'screen': 'list_detail',
        'copy': {
          'version': 1,
          'template': 'list_items_added',
          'params': {
            'actor_name': actor,
            'list_name': 'Hardware store',
            'group_name': 'Test House',
            'last_item_name': 'Nails from $actor',
            'item_names': 'Screws, Nails from $actor',
            'item_count': '2',
          },
        },
      },
      'is_read': false,
      'created_at': at.toUtc().toIso8601String(),
    };

class _Server implements HttpClientAdapter {
  _Server({this.read = false});

  /// The payment's news was read on an earlier visit.
  final bool read;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final now = DateTime.now();
    DateTime ago(int minutes) => now.subtract(Duration(minutes: minutes));
    final body = options.uri.path.endsWith('/notifications')
        ? [
            _listUpdate('n4', 'Theo', ago(5)),
            {
              ..._listUpdate('n5', 'Theo', ago(5)),
              'type': 'member_joined',
              'title': 'Theo joined Test House',
              'data': <String, dynamic>{},
            },
            _listUpdate('n3', 'Aylin', ago(6)),
            _listUpdate('n2', 'Jonas', ago(7)),
            {
              'id': 'n1',
              'user_id': 'me',
              'group_id': _groupId,
              'type': 'settlement_requested',
              'title': 'Settlement to confirm',
              'body': 'Jonas says they paid you 20.00 EUR.',
              'data': <String, dynamic>{'id': 'payment'},
              'is_read': read,
              'created_at': ago(8).toUtc().toIso8601String(),
            },
          ]
        : {'count': 4};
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
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> open(WidgetTester tester,
      {bool read = false, SettlementStatus? payment}) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = _Server(read: read);
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        dioProvider.overrideWithValue(dio),
        cachedSettlementsByGroupProvider
            .overrideWith((ref, groupId) => Stream.value([
                  if (payment != null)
                    Settlement(
                      id: 'payment',
                      groupId: groupId,
                      fromUserId: 'jonas',
                      toUserId: 'me',
                      amount: 2000,
                      status: payment,
                      createdBy: 'jonas',
                      createdAt: DateTime.utc(2026, 1, 1),
                    ),
                ])),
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
  }

  testWidgets('settlements to confirm lead; one list reads as one row',
      (tester) async {
    await open(tester);

    // Another thing happened in between; the list is said once all the same.
    expect(
        find.text('Theo and 2 others added to Hardware store'), findsOneWidget);
    expect(
        find.text(
            'Screws, Nails from Theo, Nails from Aylin, Nails from Jonas'),
        findsOneWidget);
    final settle = tester.getTopLeft(find.text('Settlement to confirm'));
    final list = tester.getTopLeft(find.textContaining('others added'));
    expect(settle.dy, lessThan(list.dy));
  });

  testWidgets('a payment waits until it is answered, not until it was read',
      (tester) async {
    await open(tester, read: true, payment: SettlementStatus.pending);
    expect(find.text('Needs you'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await open(tester, payment: SettlementStatus.confirmed);
    expect(find.text('Needs you'), findsNothing);
    expect(find.text('Settlement to confirm'), findsOneWidget);
  });
}
