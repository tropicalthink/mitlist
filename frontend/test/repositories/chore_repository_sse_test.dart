import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fakes.dart';

const _groupId = 'group-1';

/// No connection; the test pushes events by hand.
class _FakeSse extends SseService {
  _FakeSse() : super(FakeTokenStore());

  final _events = StreamController<SseEvent>.broadcast();

  @override
  Stream<SseEvent> get events => _events.stream;

  @override
  Future<void> connect(String groupId) async {}

  void emit(SseEvent event) => _events.add(event);

  @override
  void dispose() {
    _events.close();
  }
}

/// The server's current chores; counts every fetch of them.
class _CountingChoreService extends FakeChoreService {
  int listCalls = 0;

  @override
  Future<List<CurrentChore>> listCurrentChores(
    String groupId, {
    int limit = 100,
    int offset = 0,
    int dueSoonDays = 7,
  }) {
    listCalls++;
    return super.listCurrentChores(groupId,
        limit: limit, offset: offset, dueSoonDays: dueSoonDays);
  }
}

CurrentChore _chore(String id, String name) => CurrentChore.fromJson({
      'chore': {
        'id': id,
        'group_id': _groupId,
        'name': name,
        'frequency': 'weekly',
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      },
      'due_status': 'due_soon',
    });

void main() {
  late AppDatabase db;
  late _CountingChoreService remote;
  late ChoreRepository repo;
  late _FakeSse sse;

  setUp(() async {
    db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    remote = _CountingChoreService()
      ..currentChores = [_chore('c1', 'Wash dishes')];
    repo = ChoreRepository(db: db, remote: remote);
    sse = _FakeSse();
    await repo.refreshCurrentChores(_groupId);
    repo.attachSse(sse, _groupId);
  });

  tearDown(() async {
    repo.detachSse();
    sse.dispose();
    await db.close();
  });

  Future<List<String>> shownNames() async =>
      [for (final c in await repo.getCurrentChoresOnce(_groupId)) c.chore.name];

  test('a burst of housemate completions refetches the chores once', () async {
    final before = remote.listCalls;

    for (var i = 0; i < 10; i++) {
      sse.emit(SseEvent(
        type: 'chore:completed',
        groupId: _groupId,
        payload: {'chore_id': 'c1'},
      ));
    }
    // One window (250 ms) and the fetch, with room for a loaded machine.
    for (var i = 0; i < 100 && remote.listCalls == before; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(remote.listCalls - before, 1);
  });

  test('a resync refetches the chores the stream could not replay', () async {
    final before = remote.listCalls;
    remote.currentChores = [
      _chore('c1', 'Wash dishes'),
      _chore('c2', 'Take out bins'),
    ];

    sse.emit(const SseEvent(
        type: SseEvent.resyncType, groupId: _groupId, payload: {}));
    for (var i = 0; i < 100 && (await shownNames()).length < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }

    expect(await shownNames(), containsAll(['Wash dishes', 'Take out bins']));
    expect(remote.listCalls - before, 1);
  });

  test('a chore a housemate adds shows up without a pull', () async {
    remote.currentChores = [
      _chore('c1', 'Wash dishes'),
      _chore('c2', 'Take out bins'),
    ];

    sse.emit(const SseEvent(
      type: 'chore:created',
      groupId: _groupId,
      payload: {'chore_id': 'c2'},
    ));
    for (var i = 0; i < 100 && (await shownNames()).length < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }

    expect(await shownNames(), containsAll(['Wash dishes', 'Take out bins']));
  });
}
