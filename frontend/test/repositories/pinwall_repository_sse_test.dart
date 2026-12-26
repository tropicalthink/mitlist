import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/services/pinwall_service.dart';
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

/// The server's board; counts every fetch of it.
class _CountingPinwallService implements PinwallService {
  List<PinwallPost> posts = [];
  int listCalls = 0;

  @override
  Future<List<PinwallPost>> listPosts(String groupId,
      {int limit = 50, int offset = 0}) async {
    listCalls++;
    return posts;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

PinwallPost _post(String id, String content) => PinwallPost.fromJson({
      'id': id,
      'group_id': _groupId,
      'user_id': 'housemate',
      'content': content,
      'created_at': '2026-01-01T00:00:00Z',
    });

void main() {
  late AppDatabase db;
  late _CountingPinwallService remote;
  late PinwallRepository repo;
  late _FakeSse sse;

  setUp(() async {
    db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    remote = _CountingPinwallService()..posts = [_post('p1', 'Water plants')];
    repo = PinwallRepository(db: db, remote: remote);
    sse = _FakeSse();
    await repo.refreshPosts(_groupId);
    repo.attachSse(sse, _groupId);
  });

  tearDown(() async {
    repo.detachSse();
    sse.dispose();
    await db.close();
  });

  test(
      'a note about an expense a housemate deleted no longer links to it, '
      'without the board being read again', () async {
    remote.posts = [
      PinwallPost.fromJson({
        'id': 'p9',
        'group_id': _groupId,
        'user_id': 'housemate',
        'content': 'Who pays this?',
        'created_at': '2026-01-01T00:00:00Z',
        'linked_entity_type': 'expense',
        'linked_entity_id': 'expense-1',
      }),
      _post('p1', 'Water plants'),
    ];
    await repo.refreshPosts(_groupId);
    expect(
        (await repo.getPostsOnce(_groupId)).first.linkedEntityId, 'expense-1');
    final before = remote.listCalls;

    sse.emit(const SseEvent(
        type: 'expense:deleted',
        groupId: _groupId,
        payload: {'expense_id': 'expense-1'}));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final note =
        (await repo.getPostsOnce(_groupId)).singleWhere((p) => p.id == 'p9');
    expect(note.linkedEntityId, isNull);
    expect(note.linkedEntityType, isNull);
    expect(note.content, 'Who pays this?');
    expect(remote.listCalls, before);
  });

  test(
      'a burst of housemate note events refetches the board once '
      'and shows the new note', () async {
    remote.posts = [_post('p1', 'Water plants'), _post('p2', 'Buy milk')];
    final before = remote.listCalls;

    for (var i = 0; i < 10; i++) {
      sse.emit(SseEvent(
        type: i.isEven ? 'pinwall:post_moved' : 'pinwall:post_created',
        groupId: _groupId,
        payload: {'post_id': 'p${i % 2 + 1}'},
      ));
    }
    // One window (250 ms) and the fetch, with room for a loaded machine.
    for (var i = 0; i < 100 && remote.listCalls == before; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(remote.listCalls - before, 1);
    final shown = await repo.getPostsOnce(_groupId);
    expect(shown.map((p) => p.content), containsAll(['Buy milk']));
  });

  test('a resync refetches the board once', () async {
    remote.posts = [_post('p1', 'Water plants'), _post('p2', 'Buy milk')];
    final before = remote.listCalls;

    sse.emit(const SseEvent(
        type: SseEvent.resyncType, groupId: _groupId, payload: {}));
    for (var i = 0; i < 100 && remote.listCalls == before; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(remote.listCalls - before, 1);
    final shown = await repo.getPostsOnce(_groupId);
    expect(shown.map((p) => p.content), contains('Buy milk'));
  });

  test('events for another household fetch nothing', () async {
    final before = remote.listCalls;
    sse.emit(const SseEvent(
      type: 'pinwall:post_created',
      groupId: 'other-group',
      payload: {'post_id': 'x'},
    ));
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(remote.listCalls, before);
  });
}
