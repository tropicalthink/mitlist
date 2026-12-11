import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/unanswered_server.dart';

// A note linked to something made offline names that thing's temp id. The
// note must not go out before it: the server drops a temp id from the link,
// or keeps an id nothing will ever have.

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

const _groupId = 'group-1';

void main() {
  late AppDatabase db;
  late ListServer listServer;
  late PinwallServer pinServer;
  late ListRepository lists;
  late PinwallRepository pins;

  setUp(() {
    db = _memoryDb();
    listServer = ListServer();
    pinServer = PinwallServer();
    lists = ListRepository(db: db, remote: listServer, autoSync: false);
    pins = PinwallRepository(db: db, remote: pinServer);
  });

  tearDown(() async {
    lists.dispose();
    await db.close();
  });

  test(
      'a note linked to a list made offline waits for the list, then links '
      'its server id', () async {
    final list = await lists.createListOfflineFirst(
        const CreateListRequest(groupId: _groupId, name: 'Weekend'));
    await pins.createPostOfflineFirst(_groupId,
        content: 'Shopping on Saturday',
        userId: 'u1',
        linkedEntityType: 'list',
        linkedEntityId: list.id);

    await pins.drainOutboxOnce();
    expect(pinServer.posts, isEmpty);
    expect(await db.outboxFailedCount(), 0);

    await lists.drainOutboxOnce();
    await pins.drainOutboxOnce();

    expect(pinServer.posts.values.single.linkedEntityId,
        listServer.lists.keys.single);
    expect(await db.outboxCount(), 0);
  });
}
