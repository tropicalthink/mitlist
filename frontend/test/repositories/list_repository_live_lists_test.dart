import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/services/token_store.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fake_sse_server.dart';
import '../support/fakes.dart';

// A housemate's new, renamed, archived or deleted list reaches an app that
// has the household open: the server publishes list:created / list:updated /
// list:archived / list:deleted with the list id only, the repository's live
// handler refetches the household's lists, and the lists stream redraws.

const _groupId = '7b0d6a4e-3f1c-4c2a-9a51-0c6f4f1d2e01';
const _groceries = '1a2b3c4d-0000-4000-8000-000000000001';
const _party = '1a2b3c4d-0000-4000-8000-000000000002';

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

ItemList _list(String id, String name) => ItemList(
      id: id,
      groupId: _groupId,
      name: name,
      type: 'shopping',
      itemCount: 0,
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 1),
    );

/// The server's answer to GET /lists for the household.
class _ServerLists extends FakeListService {
  List<ItemList> lists = const [];
  bool unreachable = false;

  @override
  Future<List<ItemList>> listLists(String groupId,
      {int limit = 50, int offset = 0}) async {
    if (unreachable) throw const SocketException('no route');
    return lists.where((l) => l.groupId == groupId).toList();
  }
}

class _Tokens implements TokenStore {
  @override
  Future<String?> getAccessToken() async => 'token';

  @override
  Future<String?> getRefreshToken() async => 'refresh';

  @override
  Future<void> save({
    required String accessToken,
    required String refreshToken,
  }) async {}

  @override
  Future<void> clear() async {}
}

/// Waits (real time) until [done] holds, at most five seconds.
Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

void main() {
  test(
      "a housemate's new, renamed, archived and deleted lists reach the open "
      'household', () async {
    final db = _memoryDb();
    final remote = _ServerLists()..lists = [_list(_groceries, 'Groceries')];
    final repo = ListRepository(db: db, remote: remote, autoSync: false);
    final server = FakeSseServer();
    var shown = <String>[];

    await HttpOverrides.runWithHttpOverrides(() async {
      final sse = SseService(_Tokens(), null, null, Random(60));
      final sub = repo
          .watchListsByGroup(_groupId)
          .listen((lists) => shown = [for (final l in lists) l.name]..sort());
      await repo.refreshLists(_groupId);
      await _until(() => listEquals(shown, const ['Groceries']));
      expect(shown, ['Groceries']);
      repo.attachSse(sse, _groupId);
      await _until(() => server.liveStreams == 1);

      remote.lists = [_list(_groceries, 'Groceries'), _list(_party, 'Party')];
      server.publish('list:created', _groupId, {'list_id': _party});
      await _until(() => listEquals(shown, const ['Groceries', 'Party']));
      expect(shown, ['Groceries', 'Party'], reason: 'list:created');

      remote.lists = [_list(_groceries, 'Weekly shop'), _list(_party, 'Party')];
      server.publish('list:updated', _groupId, {'list_id': _groceries});
      await _until(() => listEquals(shown, const ['Party', 'Weekly shop']));
      expect(shown, ['Party', 'Weekly shop'], reason: 'list:updated');

      remote.lists = [_list(_groceries, 'Weekly shop')];
      server.publish('list:archived', _groupId, {'list_id': _party});
      await _until(() => listEquals(shown, const ['Weekly shop']));
      expect(shown, ['Weekly shop'], reason: 'list:archived');

      // Unarchived again (the server sends the same event both ways).
      remote.lists = [_list(_groceries, 'Weekly shop'), _list(_party, 'Party')];
      server.publish('list:archived', _groupId, {'list_id': _party});
      await _until(() => listEquals(shown, const ['Party', 'Weekly shop']));
      expect(shown, ['Party', 'Weekly shop'], reason: 'list:archived undone');

      // A delete is unambiguous: the list goes even when the refetch fails.
      remote.unreachable = true;
      server.publish('list:deleted', _groupId, {'list_id': _party});
      await _until(() => listEquals(shown, const ['Weekly shop']));
      expect(shown, ['Weekly shop'], reason: 'list:deleted');

      await sub.cancel();
      repo.detachSse();
      sse.dispose();
      server.shutDown();
    }, server);
    await db.close();
  });
}
