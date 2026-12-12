import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/unanswered_server.dart';

// A list made offline whose create went out but whose answer never came
// back may exist on the server under the create's idempotency key. A
// rename made before the retry must not change that create's body: the
// server answers a known key with another body with a 409, which loses the
// list and every item queued behind it.

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

void main() {
  late AppDatabase db;
  late ListServer remote;
  late ListRepository repo;

  setUp(() {
    db = _memoryDb();
    remote = ListServer();
    repo = ListRepository(db: db, remote: remote, autoSync: false);
  });

  tearDown(() async {
    repo.dispose();
    await db.close();
  });

  test('a list renamed after its create went unanswered syncs with the name',
      () async {
    final local = await repo.createListOfflineFirst(
        const CreateListRequest(groupId: 'group-1', name: 'Weekend'));
    remote.server.loseNextAnswer = true;
    await repo.drainOutboxOnce();
    expect(remote.lists.values.single.name, 'Weekend');

    await repo.updateListOfflineFirst(
        local.id, const UpdateListRequest(name: 'Party'));
    await afterBackoff(repo.drainOutboxOnce);

    expect(remote.lists.values.single.name, 'Party');
    expect(await db.outboxFailedCount(), 0);
    expect((await repo.getListsByGroupOnce('group-1')).single.name, 'Party');
  });

  test('a list renamed before its create went out syncs once, with the name',
      () async {
    await repo.createListOfflineFirst(
        const CreateListRequest(groupId: 'group-1', name: 'Weekend'));
    final local = (await repo.getListsByGroupOnce('group-1')).single;

    await repo.updateListOfflineFirst(
        local.id, const UpdateListRequest(name: 'Party'));
    await repo.drainOutboxOnce();

    expect(remote.lists.values.single.name, 'Party');
    expect(await db.outboxCount(), 0);
  });
}
