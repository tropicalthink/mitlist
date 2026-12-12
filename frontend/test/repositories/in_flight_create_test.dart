import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/unanswered_server.dart';

// A create whose request is on its way may land even if its answer never
// comes back. A rename or a delete made while it is in flight must treat
// it as sent: a rename folded into it changes the body its key went out
// with (the retry meets a 409), and a delete that drops it leaves the
// server's copy for good.

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

/// A list server whose next create lands, then hangs until [release] and
/// loses its answer.
class _SlowLists extends ListServer {
  final arrived = Completer<void>();
  final _release = Completer<void>();
  var _held = false;

  void release() => _release.complete();

  @override
  Future<ItemList> createList(CreateListRequest req,
      {String? idempotencyKey}) async {
    final list = await super.createList(req, idempotencyKey: idempotencyKey);
    if (_held) return list;
    _held = true;
    arrived.complete();
    await _release.future;
    throw answerLost('/lists');
  }
}

void main() {
  late AppDatabase db;
  late _SlowLists remote;
  late ListRepository repo;

  setUp(() {
    db = _memoryDb();
    remote = _SlowLists();
    repo = ListRepository(db: db, remote: remote, autoSync: false);
  });

  tearDown(() async {
    repo.dispose();
    await db.close();
  });

  Future<ItemList> createInFlight() async {
    final local = await repo.createListOfflineFirst(
        const CreateListRequest(groupId: 'group-1', name: 'Weekend'));
    return local;
  }

  test('a list renamed while its create is in flight syncs with the name',
      () async {
    final local = await createInFlight();
    final draining = repo.drainOutboxOnce();
    await remote.arrived.future;

    await repo.updateListOfflineFirst(
        local.id, const UpdateListRequest(name: 'Party'));
    remote.release();
    await draining;
    await afterBackoff(repo.drainOutboxOnce);

    expect(remote.lists.values.single.name, 'Party');
    expect(await db.outboxCount(), 0);
  });

  test('a list deleted while its create is in flight is not kept', () async {
    final local = await createInFlight();
    final draining = repo.drainOutboxOnce();
    await remote.arrived.future;

    await repo.deleteListOfflineFirst(local.id);
    remote.release();
    await draining;
    await afterBackoff(repo.drainOutboxOnce);

    expect(remote.lists, isEmpty);
    expect(await db.outboxCount(), 0);
  });
}
