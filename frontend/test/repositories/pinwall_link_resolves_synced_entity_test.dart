import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/unanswered_server.dart';

// The composer keeps the id of the thing picked for a note's link. When that
// thing was made offline and syncs while the note is being written, the note
// is pinned with a temp id that no queued op names any more: it must still
// go out linked to the server's id.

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
    pins = PinwallRepository(
      db: db,
      remote: pinServer,
      resolveLinkedId: (type, id) async =>
          type == 'list' ? lists.resolveListId(id) : id,
    );
  });

  tearDown(() async {
    lists.dispose();
    await db.close();
  });

  test(
      'a note linked to a list that synced while it was written links the '
      "list's server id", () async {
    final list = await lists.createListOfflineFirst(
        const CreateListRequest(groupId: _groupId, name: 'Weekend'));
    await lists.drainOutboxOnce();

    await pins.createPostOfflineFirst(_groupId,
        content: 'Shopping on Saturday',
        userId: 'u1',
        linkedEntityType: 'list',
        linkedEntityId: list.id);
    await pins.drainOutboxOnce();

    expect(pinServer.posts.values.single.linkedEntityId,
        listServer.lists.keys.single);
  });
}
