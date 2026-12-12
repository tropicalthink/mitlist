import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/models/notification_models.dart';
import 'package:mitlist/repositories/account_repository.dart';
import 'package:mitlist/services/notification_service.dart';
import 'package:mitlist/storage/app_database.dart';

// A notification read or delete, or a preference change, the server refused
// (a 4xx: not allowed, say) changed nothing there. It waits in the sync sheet
// for Retry or Discard, and meanwhile the inbox and the preferences show what
// the server holds. A Retry that gets through updates the saved inbox and
// preferences, the copies the screens paint first and offline.

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

DioException _forbidden(String path) => DioException(
      requestOptions: RequestOptions(path: path),
      response:
          Response(requestOptions: RequestOptions(path: path), statusCode: 403),
      type: DioExceptionType.badResponse,
    );

NotificationModel _notification(String id, {bool isRead = false}) =>
    NotificationModel(
      id: id,
      userId: 'u1',
      type: 'list_item_added',
      title: 'Title',
      body: 'Body',
      data: null,
      isRead: isRead,
      readAt: null,
      createdAt: DateTime.utc(2026, 1, 1),
    );

/// The notification endpoints, refusing every write while [refuse] is set.
/// Each read is kept as the response cache keeps it: the saved copy.
class _Inbox implements NotificationService {
  bool refuse = true;
  final inbox = {'n1': _notification('n1'), 'n2': _notification('n2')};
  var prefs =
      const NotificationPreferenceModel(id: 'p1', userId: 'u1', groupId: 'g1');

  List<NotificationModel>? savedPage;
  int? savedCount;
  List<NotificationPreferenceModel>? savedPrefs;

  @override
  Future<List<NotificationModel>> listNotifications(
          {int limit = 50,
          int offset = 0,
          DateTime? beforeCreatedAt,
          String? beforeId}) async =>
      savedPage = inbox.values.skip(offset).take(limit).toList();

  @override
  Future<int> countUnreadNotifications() async =>
      savedCount = inbox.values.where((n) => !n.isRead).length;

  @override
  Future<List<NotificationPreferenceModel>> getPreferences() async =>
      savedPrefs = [prefs];

  @override
  Future<void> markAsRead(String id) async {
    if (refuse) throw _forbidden('/notifications/$id/read');
    inbox[id] = _notification(id, isRead: true);
  }

  @override
  Future<void> markAllAsRead({DateTime? before}) async {
    if (refuse) throw _forbidden('/notifications/read-all');
    for (final id in inbox.keys) {
      inbox[id] = _notification(id, isRead: true);
    }
  }

  @override
  Future<void> deleteNotification(String id) async {
    if (refuse) throw _forbidden('/notifications/$id');
    inbox.remove(id);
  }

  @override
  Future<void> updatePreference(NotificationPreferenceModel pref) async {
    if (refuse) throw _forbidden('/notifications/preferences');
    prefs = NotificationPreferenceModel.fromJson(
        {...pref.toPatchJson(), 'id': 'p1', 'user_id': 'u1'});
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void main() {
  late AppDatabase db;
  late _Inbox remote;
  late AccountRepository account;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = _memoryDb();
    remote = _Inbox();
    account = AccountRepository(
      db: db,
      updateMe: (_) async {},
      notifications: remote,
      onLocalWrite: () {},
    );
    // The inbox and preferences screens' first load.
    await remote.listNotifications();
    await remote.countUnreadNotifications();
    await remote.getPreferences();
  });

  tearDown(() => db.close());

  /// Sends the queue; the server refuses the one change in it.
  Future<void> refused() async {
    await account.drainOutboxOnce();
    expect(await db.outboxFailedCount(), 1, reason: 'in the sync sheet');
  }

  /// Retry on the failed change, as the sync sheet's Retry does, and the
  /// drain that sends it.
  Future<void> retry() async {
    remote.refuse = false;
    await db.resetFailedOutboxOps();
    await account.drainOutboxOnce();
    expect(await db.outboxCount(), 0,
        reason: 'the retried change went through');
  }

  Future<Map<String, bool>> inbox() async => {
        for (final n in await account
            .withPendingNotificationWrites(await remote.listNotifications()))
          n.id: n.isRead,
      };

  Map<String, bool> saved() =>
      {for (final n in remote.savedPage!) n.id: n.isRead};

  test('a refused read shows unread; a Retry saves it read', () async {
    await account.markNotificationRead('n1');
    await refused();

    expect(await inbox(), {'n1': false, 'n2': false});
    expect(await account.unreadCountWithPending(2), 2);

    await retry();
    expect(saved(), {'n1': true, 'n2': false});
    expect(remote.savedCount, 1);
  });

  test('a refused read-all shows unread; a Retry saves it read', () async {
    await account.markAllNotificationsRead();
    await refused();

    expect(await inbox(), {'n1': false, 'n2': false});
    expect(await account.unreadCountWithPending(2), 2);

    await retry();
    expect(saved(), {'n1': true, 'n2': true});
    expect(remote.savedCount, 0);
  });

  test('a refused delete shows it again; a Retry saves it gone', () async {
    await account.deleteNotification('n1', wasUnread: true);
    await refused();

    expect(await inbox(), {'n1': false, 'n2': false});
    expect(await account.unreadCountWithPending(2), 2);

    await retry();
    expect(saved(), {'n2': false});
    expect(remote.savedCount, 1);
  });

  test('a refused preference shows the server one; a Retry saves the new one',
      () async {
    await account.queueNotificationPreference(const NotificationPreferenceModel(
        id: 'p1', userId: 'u1', groupId: 'g1', choreDue: false));
    await refused();

    final shown = await account.withPendingPreferences([remote.prefs]);
    expect(shown.single.choreDue, isTrue);

    await retry();
    expect(remote.savedPrefs!.single.choreDue, isFalse);
  });
}
