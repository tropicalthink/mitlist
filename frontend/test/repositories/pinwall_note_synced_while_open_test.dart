import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/unanswered_server.dart';

// A note's editor sheet keeps the id the note had when it opened. A note
// pinned a moment ago has its temp id then; when its create syncs while the
// sheet is open, an edit, a move or a delete made there must still reach
// the note on the server.

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

const _groupId = 'g1';

void main() {
  late AppDatabase db;
  late PinwallServer server;
  late PinwallRepository repo;

  setUp(() {
    db = _memoryDb();
    server = PinwallServer();
    repo = PinwallRepository(db: db, remote: server);
  });

  tearDown(() => db.close());

  /// Pins a note and syncs it; returns the temp id a sheet opened on it
  /// before the sync still holds.
  Future<String> pinnedThenSynced() async {
    final tempId = await repo.createPostOfflineFirst(_groupId,
        content: 'Buy milk', userId: 'u1');
    await repo.drainOutboxOnce();
    expect(server.posts.keys, ['server-post-1']);
    return tempId;
  }

  test('an edit saved from a sheet opened before the note synced reaches it',
      () async {
    final tempId = await pinnedThenSynced();

    await repo.updatePostOfflineFirst(_groupId, tempId,
        content: 'Buy oat milk', color: '', size: '');
    await repo.drainOutboxOnce();

    expect(server.updates, ['server-post-1']);
    expect((await repo.getPostsOnce(_groupId)).single.content, 'Buy oat milk');
    expect(await db.outboxCount(), 0);
  });

  test('a move made with the id the note had before it synced reaches it',
      () async {
    final tempId = await pinnedThenSynced();

    await repo.updatePostPositionOfflineFirst(_groupId, tempId, 40, 60);
    await repo.drainOutboxOnce();

    expect(server.moves, ['server-post-1']);
    expect((await repo.getPostsOnce(_groupId)).single.posX, 40);
  });

  test('a delete from a sheet opened before the note synced removes it',
      () async {
    final tempId = await pinnedThenSynced();

    await repo.deletePostOfflineFirst(_groupId, tempId);
    await repo.drainOutboxOnce();

    expect(server.posts, isEmpty);
    expect(await repo.getPostsOnce(_groupId), isEmpty);
    expect(await db.outboxCount(), 0);
  });
}
