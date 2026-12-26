import 'dart:convert';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' show DateUtils;
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fakes.dart';

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

const _groupId = 'g1';

Chore _chore(String id, {String name = 'Dishes', String? category}) => Chore(
      id: id,
      groupId: _groupId,
      name: name,
      rotationType: 'none',
      frequency: 'weekly',
      isActive: true,
      category: category,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

CurrentChore _current(String id,
        {String status = 'pending', String? next, ChoreOffer? offer}) =>
    CurrentChore(
      chore: _chore(id),
      pendingAssignment: ChoreAssignment(
        id: 'a-$id',
        choreId: id,
        userId: 'u1',
        status: status,
        dueDate: DateTime.now(),
        assignedAt: DateTime(2026, 1, 1),
        completedAt: null,
      ),
      dueStatus: 'due_today',
      assignedToMe: true,
      nextAssigneeUserId: next,
      marks: const [],
      offer: offer,
    );

/// A fake server that records every write and can be switched offline.
class _RecordingChoreService extends FakeChoreService {
  bool offline = false;
  Exception? deleteError;

  /// Chores a housemate deleted: a write naming one answers 404.
  final Set<String> gone = {};

  void _checkExists(String id) {
    if (gone.contains(id)) {
      throw apiException(fakeDioException(statusCode: 404));
    }
  }

  final List<String> calls = [];
  final List<String?> idempotencyKeys = [];
  final List<ChoreSubtask> serverSubtasks = [];
  int _subtaskSeq = 0;

  void _check() {
    if (offline) throw Exception('offline');
  }

  @override
  Future<List<CurrentChore>> listCurrentChores(
    String groupId, {
    int limit = 100,
    int offset = 0,
    int dueSoonDays = 7,
  }) async {
    _check();
    return super.listCurrentChores(groupId);
  }

  @override
  Future<Chore> createChore(CreateChoreRequest req,
      {String? idempotencyKey}) async {
    _check();
    calls.add('create');
    return super.createChore(req, idempotencyKey: idempotencyKey);
  }

  @override
  Future<Chore> updateChoreBody(String id, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    _check();
    _checkExists(id);
    calls.add(body.containsKey('is_active')
        ? 'active:$id:${body['is_active']}'
        : 'update:$id:${body['name']}');
    return _chore(id, name: body['name'] as String? ?? 'Dishes');
  }

  @override
  Future<void> deleteChore(String id, {String? idempotencyKey}) async {
    _check();
    calls.add('delete:$id');
    if (deleteError != null) throw deleteError!;
  }

  /// The turn each chore is on now, when a housemate has moved it on; a
  /// write naming an older turn answers 409 like the server.
  final Map<String, String> turnNow = {};

  void _checkTurn(String id, String? assignmentId) {
    final now = turnNow[id];
    if (now != null && assignmentId != null && assignmentId != now) {
      throw apiException(fakeDioException(statusCode: 409));
    }
  }

  final List<DateTime?> completedAts = [];

  @override
  Future<void> completeChore(String id,
      {String? notes,
      String? doneBy,
      String? assignmentId,
      DateTime? completedAt,
      String? idempotencyKey}) async {
    _check();
    _checkExists(id);
    _checkTurn(id, assignmentId);
    calls.add(doneBy == null ? 'complete:$id' : 'complete:$id:$doneBy');
    idempotencyKeys.add(idempotencyKey);
    completedAts.add(completedAt);
  }

  @override
  Future<void> skipChore(String id,
      {String? skipReason,
      String? assignmentId,
      DateTime? completedAt,
      String? idempotencyKey}) async {
    _check();
    _checkExists(id);
    _checkTurn(id, assignmentId);
    calls.add('skip:$id:$skipReason');
  }

  @override
  Future<void> rescheduleChore(String id,
      {DateTime? dueDate, String? assigneeId, String? idempotencyKey}) async {
    _check();
    _checkExists(id);
    calls.add('hand:$id:$assigneeId');
  }

  @override
  Future<void> answerOffer(String id, ChoreOffer offer,
      {required bool yes, String? idempotencyKey}) async {
    _check();
    _checkExists(id);
    calls.add('${yes ? 'yes' : 'no'}:$id:${offer.kind}');
  }

  final List<String?> undoTurns = [];

  @override
  Future<void> undoLastChoreExecution(String id,
      {String? assignmentId, String? idempotencyKey}) async {
    _check();
    _checkExists(id);
    calls.add('undo:$id');
    undoTurns.add(assignmentId);
  }

  @override
  Future<List<ChoreSubtask>> listSubtasks(String choreId) async {
    _check();
    return [...serverSubtasks.where((s) => s.choreId == choreId)];
  }

  @override
  Future<ChoreSubtask> createSubtask(String choreId, String title,
      {String? idempotencyKey}) async {
    _check();
    calls.add('createSubtask:$choreId:$title');
    final s = ChoreSubtask(
      id: 'st-${++_subtaskSeq}',
      choreId: choreId,
      title: title,
    );
    serverSubtasks.add(s);
    return s;
  }

  @override
  Future<ChoreSubtask> updateSubtask(String subtaskId,
      {String? title,
      bool? completed,
      int? position,
      String? assignmentId,
      DateTime? tickedAt,
      String? idempotencyKey}) async {
    _check();
    calls.add('updateSubtask:$subtaskId:$completed');
    final i = serverSubtasks.indexWhere((s) => s.id == subtaskId);
    final s = serverSubtasks[i];
    return serverSubtasks[i] = ChoreSubtask(
        id: s.id, choreId: s.choreId, title: s.title, completed: completed!);
  }

  @override
  Future<void> deleteSubtask(String subtaskId, {String? idempotencyKey}) async {
    _check();
    calls.add('deleteSubtask:$subtaskId');
    serverSubtasks.removeWhere((s) => s.id == subtaskId);
  }
}

void main() {
  late AppDatabase db;
  late _RecordingChoreService remote;
  late ChoreRepository repo;

  setUp(() {
    db = _memoryDb();
    remote = _RecordingChoreService();
    // A no-op session hook: writes only queue, so each test drains
    // explicitly, like the coordinator does once back online.
    repo = ChoreRepository(db: db, remote: remote, onLocalWrite: () {});
  });

  tearDown(() => db.close());

  Future<void> seedServer(List<CurrentChore> chores) async {
    remote.currentChores = chores;
    await repo.refreshCurrentChores(_groupId);
  }

  Future<List<CurrentChore>> cached() => repo.getCurrentChoresOnce(_groupId);

  group('edit offline —', () {
    test('patches the cache, survives a refresh and syncs on drain', () async {
      await seedServer([_current('c1')]);
      remote.offline = true;

      await repo.updateOfflineFirst(
        _chore('c1', category: 'Kitchen'),
        const UpdateChoreRequest(name: 'Dishes & pans', frequency: 'daily'),
      );

      var chore = (await cached()).single.chore;
      expect(chore.name, 'Dishes & pans');
      expect(chore.frequency, 'daily');
      // The server clears an omitted category; the offline view matches.
      expect(chore.category, isNull);

      // A refresh landing before the drain must not revert the edit.
      remote.offline = false;
      await repo.refreshCurrentChores(_groupId);
      expect((await cached()).single.chore.name, 'Dishes & pans');

      await repo.drainOutboxOnce();
      expect(remote.calls, ['update:c1:Dishes & pans']);
      expect(await db.outboxCount(), 0);
    });

    test('an edit of an unsynced chore follows its create to the server id',
        () async {
      remote.offline = true;
      final created = await repo.createOfflineFirst(
          const CreateChoreRequest(groupId: _groupId, name: 'Bins'));
      final local = (await cached()).single.chore;
      await repo.updateOfflineFirst(
          local, const UpdateChoreRequest(name: 'Bins out'));
      expect((await cached()).single.chore.name, 'Bins out');

      remote.offline = false;
      remote.createdChoreId = 'server-1';
      await repo.drainOutboxOnce();

      expect(created.chore.id, startsWith('local-'));
      expect(remote.calls, ['create', 'update:server-1:Bins out'],
          reason: 'the local id is never sent');
      // The cached row already carries the server id.
      expect((await cached()).single.chore.id, 'server-1');
    });
  });

  group('delete offline —', () {
    test('removes the chore, keeps it gone across a refresh, deletes on drain',
        () async {
      await seedServer([_current('c1'), _current('c2')]);
      remote.offline = true;

      await repo.deleteOfflineFirst('c1', groupId: _groupId, name: 'Dishes');
      expect((await cached()).map((c) => c.chore.id), ['c2']);

      remote.offline = false;
      await repo.refreshCurrentChores(_groupId);
      expect((await cached()).map((c) => c.chore.id), ['c2'],
          reason: 'a queued delete is replayed over the server snapshot');

      await repo.drainOutboxOnce();
      expect(remote.calls, ['delete:c1']);
      expect(await db.outboxCount(), 0);
    });

    test('changes to a chore a housemate deleted are dropped, not failed',
        () async {
      await seedServer([_current('c1'), _current('c2')]);
      remote.offline = true;
      await repo.completeOfflineFirst('c1', groupId: _groupId);
      await repo.updateOfflineFirst(
          _chore('c1'), const UpdateChoreRequest(name: 'Dishes & pans'));
      await repo.skipOfflineFirst('c1', groupId: _groupId);

      remote
        ..offline = false
        ..gone.add('c1')
        ..currentChores = [_current('c2')];
      await repo.drainOutboxOnce();

      expect(await db.outboxCount(), 0,
          reason: 'nothing left to retry or to show as failed');
      expect((await cached()).map((c) => c.chore.id), ['c2']);
    });

    test('a chore already deleted on the server counts as deleted', () async {
      await seedServer([_current('c1')]);
      remote.deleteError = apiException(fakeDioException(statusCode: 404));

      await repo.deleteOfflineFirst('c1', groupId: _groupId);
      await repo.drainOutboxOnce();

      expect(await db.outboxCount(), 0, reason: 'a 404 is not a failure');
    });

    test('deleting an unsynced chore drops its queued ops without a request',
        () async {
      remote.offline = true;
      final created = await repo.createOfflineFirst(
          const CreateChoreRequest(groupId: _groupId, name: 'Bins'));
      final id = created.chore.id;
      await repo.completeOfflineFirst(id, groupId: _groupId);
      await repo.addSubtaskOfflineFirst(created.chore, 'Kitchen bin');
      expect(await db.outboxCount(), 3);

      await repo.deleteOfflineFirst(id, groupId: _groupId);

      expect(await cached(), isEmpty);
      expect(await db.outboxCount(), 0);
      remote.offline = false;
      await repo.drainOutboxOnce();
      expect(remote.calls, isEmpty);
    });
  });

  group('complete / skip / undo —', () {
    test('every completion gets its own idempotency key', () async {
      // Keyed on the chore alone, the server replayed the first completion
      // of a recurring chore for every later one within its 7-day window.
      await seedServer([_current('c1')]);
      await repo.completeOfflineFirst('c1', groupId: _groupId);
      // Tried already, so the undo is sent rather than withdrawing it.
      final first = (await db.getOutboxOpsByType('completeChore')).single;
      await db.markOutboxAttempt(first.id, error: 'offline');
      await repo.undoOfflineFirst('c1', groupId: _groupId);
      await repo.completeOfflineFirst('c1', groupId: _groupId);

      final keys = [
        for (final op in await db.getOutboxOpsByType('completeChore'))
          op.idempotencyKey,
      ];
      expect(keys, hasLength(2));
      expect(keys.toSet(), hasLength(2));
    });

    test('a queued completion survives a refresh that predates the drain',
        () async {
      await seedServer([_current('c1')]);
      await repo.completeOfflineFirst('c1', groupId: _groupId);

      // The server has not seen the completion yet.
      await repo.refreshCurrentChores(_groupId);
      expect((await cached()).single.pendingAssignment?.status, 'completed');
    });

    // A housemate finished the turn (it moved on to the next person) while
    // this device's tap waited in the queue: sending it would complete or
    // skip the next person's turn. The server refuses a stale turn; the op
    // is done, not failed.
    for (final action in ['complete', 'skip']) {
      test('a queued $action of a turn that has moved on changes nothing',
          () async {
        await seedServer([_current('c1')]);
        remote.offline = true;
        if (action == 'complete') {
          await repo.completeOfflineFirst('c1', groupId: _groupId);
        } else {
          await repo.skipOfflineFirst('c1', groupId: _groupId);
        }

        remote.turnNow['c1'] = 'a-next';
        remote.offline = false;
        await repo.drainOutboxOnce();

        expect(remote.calls, isEmpty);
        expect(await db.outboxCount(), 0);
        expect(await db.getFailedOutboxOps(), isEmpty);
      });
    }

    // Sent later, a completion says when it was done, so the server counts
    // the next turn from the tap, not from when the phone got signal.
    test('a completion sent later says when it was done', () async {
      await seedServer([_current('c1')]);
      remote.offline = true;
      final tapped = DateTime.now();
      await repo.completeOfflineFirst('c1', groupId: _groupId);

      await Future<void>.delayed(const Duration(milliseconds: 1100));
      remote.offline = false;
      final sent = DateTime.now();
      await repo.drainOutboxOnce();

      final at = remote.completedAts.single;
      expect(at, isNotNull);
      expect(at!.isBefore(sent), isTrue,
          reason: 'the time of the tap, not of the send');
      expect(at.difference(tapped).abs(), lessThan(const Duration(seconds: 1)));
    });

    // Skipped here, the row shows the next person's turn; Done on it is
    // that person's turn done, as the server will make it.
    test('Done after a skip here is the next person\'s turn', () async {
      await seedServer([
        CurrentChore(
          chore: _chore('c1'),
          pendingAssignment: ChoreAssignment(
            id: 'a-c1',
            choreId: 'c1',
            userId: 'u1',
            status: 'pending',
            dueDate: DateTime.now(),
            assignedAt: DateTime(2026, 1, 1),
            completedAt: null,
          ),
          dueStatus: 'due_today',
          assignedToMe: true,
          nextAssigneeUserId: 'u2',
        ),
      ]);
      remote.offline = true;
      await repo.skipOfflineFirst('c1', groupId: _groupId);
      await repo.completeOfflineFirst('c1', groupId: _groupId);

      final turn = (await cached()).single;
      expect(turn.pendingAssignment?.status, 'completed');
      expect(turn.pendingAssignment?.userId, 'u2');
      expect(turn.nextAssigneeUserId, isNull,
          reason: 'who comes after u2 is not known here');
    });

    // Done after a skip here is the turn after the skipped one, on its own
    // day, also where the next person is not known (one member, or turns
    // chosen as they come): what is done next counts from that day.
    test('Done after a skip here moves to the next turn\'s day', () async {
      final due = DateTime.now().add(const Duration(days: 2));
      await seedServer([
        CurrentChore(
          chore: _chore('c1'),
          pendingAssignment: ChoreAssignment(
            id: 'a-c1',
            choreId: 'c1',
            userId: 'u1',
            status: 'pending',
            dueDate: due,
            assignedAt: DateTime(2026, 1, 1),
            completedAt: null,
          ),
          dueStatus: 'due_soon',
          assignedToMe: true,
        ),
      ]);
      remote.offline = true;
      await repo.skipOfflineFirst('c1', groupId: _groupId);
      await repo.completeOfflineFirst('c1', groupId: _groupId);

      final turn = (await cached()).single.pendingAssignment!;
      expect(turn.status, 'completed');
      expect(DateUtils.dateOnly(turn.dueDate!.toLocal()),
          DateUtils.dateOnly(due.add(const Duration(days: 7))));
    });

    // A chore with no schedule gets no day for its next turn: skipped
    // here, the next person's turn shows without one, as the server makes
    // it.
    test('a skip of a chore with no schedule leaves the next turn undated',
        () async {
      await seedServer([
        CurrentChore(
          chore: Chore(
            id: 'c1',
            groupId: _groupId,
            name: 'Descale',
            rotationType: 'manual',
            frequency: 'none',
            isActive: true,
            createdAt: DateTime(2026, 1, 1),
            updatedAt: DateTime(2026, 1, 1),
          ),
          pendingAssignment: ChoreAssignment(
            id: 'a-c1',
            choreId: 'c1',
            userId: 'u1',
            status: 'pending',
            dueDate: DateTime.now().add(const Duration(days: 1)),
            assignedAt: DateTime(2026, 1, 1),
            completedAt: null,
          ),
          dueStatus: 'due_soon',
          assignedToMe: true,
        ),
      ]);
      remote.offline = true;
      await repo.skipOfflineFirst('c1', groupId: _groupId);

      expect((await cached()).single.pendingAssignment?.dueDate, isNull);
    });

    // Moving a turn skipped here moves the next person's turn (the one the
    // row shows, and the one the server moves): the row is due that day.
    test('moving a turn skipped here moves the next one', () async {
      await seedServer([_current('c1')]);
      remote.offline = true;
      await repo.skipOfflineFirst('c1', groupId: _groupId);
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      await repo.rescheduleOfflineFirst('c1', tomorrow, groupId: _groupId);

      final turn = (await cached()).single.pendingAssignment!;
      expect(DateUtils.dateOnly(turn.dueDate!.toLocal()),
          DateUtils.dateOnly(tomorrow));
    });

    // Undo of a Done still waiting to go out takes it back: nothing is
    // sent, so a housemate's Done meanwhile cannot be undone instead.
    test('undo of a Done not yet sent sends nothing', () async {
      await seedServer([_current('c1')]);
      remote.offline = true;
      await repo.completeOfflineFirst('c1', groupId: _groupId);
      await repo.undoOfflineFirst('c1', groupId: _groupId);
      expect((await cached()).single.pendingAssignment?.status, 'pending');

      remote.offline = false;
      await repo.drainOutboxOnce();
      expect(remote.calls, isEmpty);
      expect(await db.outboxCount(), 0);
    });

    // A Done refused because a housemate finished the turn first never
    // happened: the undo queued after it is not sent either (it would take
    // back theirs).
    test('undo after a Done a housemate beat is not sent', () async {
      await seedServer([_current('c1')]);
      await repo.completeOfflineFirst('c1', groupId: _groupId);
      // Tried once while offline: it may have reached the server, so undo
      // cannot simply withdraw it.
      final done = (await db.getOutboxOpsByType('completeChore')).single;
      await db.markOutboxAttempt(done.id, error: 'offline');
      await repo.undoOfflineFirst('c1', groupId: _groupId);

      remote.turnNow['c1'] = 'a-c1-next';
      await db.customStatement('UPDATE outbox_ops SET last_attempt_at = NULL');
      await repo.drainOutboxOnce();

      expect(remote.calls, isEmpty);
      expect(await db.outboxCount(), 0);
    });

    // Undo after the Done went out names the turn it takes back, so the
    // server refuses it if a housemate has finished the next one since.
    test('undo after the Done went out names its turn', () async {
      await seedServer([_current('c1')]);
      await repo.completeOfflineFirst('c1', groupId: _groupId);
      await repo.drainOutboxOnce();

      await repo.undoOfflineFirst('c1', groupId: _groupId);
      await repo.drainOutboxOnce();

      expect(remote.calls, ['complete:c1', 'undo:c1']);
      expect(remote.undoTurns, ['a-c1']);
    });

    // In the chore's sheet: the reader did it, a housemate did it after them,
    // and that one is taken back.
    test('undo of the turn shown names that one, not the one done here before',
        () async {
      await seedServer([_current('c1')]);
      await repo.completeOfflineFirst('c1', groupId: _groupId);
      await repo.drainOutboxOnce();

      await repo.undoOfflineFirst('c1', groupId: _groupId, turnId: 'theirs');
      await repo.drainOutboxOnce();

      expect(remote.undoTurns, ['theirs']);
    });

    // The undo puts the earlier turn back and takes the one shown away
    // (the server's UndoChoreTurn). A Done queued behind it that named the
    // turn shown was answered "already done" and dropped: the person had
    // done the chore, and it stayed open.
    test('a Done behind an undo still queued is not of the turn that goes',
        () async {
      // Shown: the turn after a housemate's Done.
      await seedServer([_current('c1')]);
      await repo.undoOfflineFirst('c1', groupId: _groupId);
      await repo.completeOfflineFirst('c1', groupId: _groupId);

      // After the undo the server is on the housemate's turn again.
      remote.turnNow['c1'] = 'a-c1-before';
      await repo.drainOutboxOnce();

      expect(remote.calls, ['undo:c1', 'complete:c1']);
      expect(await db.outboxCount(), 0);
    });

    test('and names the turn the undo puts back when that is known', () async {
      await seedServer([_current('c1')]);
      await repo.completeOfflineFirst('c1', groupId: _groupId);
      await repo.drainOutboxOnce();
      // The chore moved on to the next turn, which the screen now shows.
      remote.currentChores = [
        CurrentChore(
          chore: _chore('c1'),
          pendingAssignment: ChoreAssignment(
            id: 'a-c1-next',
            choreId: 'c1',
            userId: 'u2',
            status: 'pending',
            dueDate: DateTime.now(),
            assignedAt: DateTime(2026, 1, 8),
            completedAt: null,
          ),
          dueStatus: 'due_today',
          assignedToMe: false,
        ),
      ];
      await repo.refreshCurrentChores(_groupId);

      await repo.undoOfflineFirst('c1', groupId: _groupId);
      await repo.completeOfflineFirst('c1', groupId: _groupId);

      final again = (await db.getOutboxOpsByType('completeChore')).single;
      expect(jsonDecode(again.payloadJson)['assignmentId'], 'a-c1');

      // That turn is done again: the next Done is of the one after it, and
      // is not answered "already done".
      await repo.completeOfflineFirst('c1', groupId: _groupId);
      final next = (await db.getOutboxOpsByType('completeChore')).last;
      expect(jsonDecode(next.payloadJson)['assignmentId'], isNull);
    });

    test('skip with a reason is queued (no direct request)', () async {
      await seedServer([_current('c1')]);
      remote.offline = true;
      await repo.skipOfflineFirst('c1', reason: 'Away', groupId: _groupId);
      expect((await cached()).single.pendingAssignment?.status, 'skipped');

      remote.offline = false;
      await repo.drainOutboxOnce();
      expect(remote.calls, ['skip:c1:Away']);
    });

    test('completing an unsynced chore settles it; undo puts it back',
        () async {
      remote.offline = true;
      final created = await repo.createOfflineFirst(
          const CreateChoreRequest(groupId: _groupId, name: 'Bins'));
      final id = created.chore.id;

      await repo.completeOfflineFirst(id, groupId: _groupId);
      final done = (await cached()).single.pendingAssignment;
      expect(done?.status, 'completed');
      expect(done?.completedAt, isNotNull);

      await repo.undoOfflineFirst(id, groupId: _groupId);
      expect((await cached()).single.pendingAssignment, isNull);
    });

    test('an op whose create was discarded is dropped, never sent', () async {
      remote.offline = true;
      final created = await repo.createOfflineFirst(
          const CreateChoreRequest(groupId: _groupId, name: 'Bins'));
      final id = created.chore.id;
      await repo.completeOfflineFirst(id);
      // The failed-changes sheet discards the create.
      final create = (await db.getOutboxOpsByType('createChore')).single;
      await db.deleteOutboxOp(create.id);

      remote.offline = false;
      await repo.drainOutboxOnce();

      expect(remote.calls, isEmpty);
      expect(await db.outboxCount(), 0);
    });

    test('a create deleted while in flight deletes the server copy', () async {
      remote.offline = true;
      await repo.createOfflineFirst(
          const CreateChoreRequest(groupId: _groupId, name: 'Bins'));
      final localId = (await cached()).single.chore.id;
      remote.offline = false;
      remote.createdChoreId = 'server-1';
      // The person deletes it while the POST is on the wire.
      final racing = _DeleteDuringCreate(remote);
      final racingRepo =
          ChoreRepository(db: db, remote: racing, onLocalWrite: () {});
      racing.onCreate =
          () => racingRepo.deleteOfflineFirst(localId, groupId: _groupId);

      await racingRepo.drainOutboxOnce();
      // The delete is queued behind the pass that discovered it.
      await racingRepo.drainOutboxOnce();

      expect(racing.calls, ['create', 'delete:server-1']);
      expect(await db.outboxCount(), 0);
    });
  });

  // More of them in chore_note_repository_test.dart.
  group('subtasks offline —', () {
    Future<List<ChoreSubtask>> subtasks([String id = 'c1']) async =>
        (await repo.getCachedChore(_groupId, id))!.subtasks ?? const [];

    setUp(() async {
      await seedServer([_current('c1')]);
      await repo.readSubtasks(_chore('c1'));
    });

    test('add, tick and delete work offline and sync in order', () async {
      remote.offline = true;
      await repo.addSubtaskOfflineFirst(_chore('c1'), 'Sponge');
      await repo.addSubtaskOfflineFirst(_chore('c1'), 'Soap');
      final [a, b] = await subtasks();
      await repo.tickSubtaskOfflineFirst(_chore('c1'), a.id, true);
      await repo.deleteSubtaskOfflineFirst(_chore('c1'), b.id);

      final offline = (await subtasks()).single;
      expect(offline.title, 'Sponge');
      expect(offline.completed, isTrue);
      expect(offline.id, startsWith('local-'));
      // Deleting the never-synced subtask dropped its create.
      expect(await db.outboxCount(), 2);

      remote.offline = false;
      await repo.drainOutboxOnce();
      expect(
          remote.calls, ['createSubtask:c1:Sponge', 'updateSubtask:st-1:true']);
      expect((await subtasks()).single.id, 'st-1');
      expect((await subtasks()).single.completed, isTrue);
    });

    test('a tick made with the local id after the create synced is retargeted',
        () async {
      await repo.addSubtaskOfflineFirst(_chore('c1'), 'Sponge');
      final a = (await subtasks()).single;
      await repo.drainOutboxOnce();

      // The panel still holds the local id.
      await repo.tickSubtaskOfflineFirst(_chore('c1'), a.id, true);
      await repo.drainOutboxOnce();

      expect(remote.calls.last, 'updateSubtask:st-1:true');
    });

    test('subtasks of an unsynced chore follow it to the server id', () async {
      remote.offline = true;
      final created = await repo.createOfflineFirst(
          const CreateChoreRequest(groupId: _groupId, name: 'Bins'));
      await repo.addSubtaskOfflineFirst(created.chore, 'Kitchen bin');

      remote.offline = false;
      remote.createdChoreId = 'server-1';
      await repo.drainOutboxOnce();

      expect(remote.calls, ['create', 'createSubtask:server-1:Kitchen bin']);
    });

    test('a refresh before the drain keeps queued subtask edits', () async {
      await repo.addSubtaskOfflineFirst(_chore('c1'), 'Sponge');
      await repo.refreshCurrentChores(_groupId);
      expect((await subtasks()).map((s) => s.title), ['Sponge']);
      // Server has nothing yet.
      await repo.readSubtasks(_chore('c1'));
      expect((await subtasks()).map((s) => s.title), ['Sponge']);
    });
  });

  group('between housemates, offline —', () {
    setUp(() => remote.offline = false);

    Future<void> sent(List<String> calls) async {
      remote.offline = false;
      await repo.drainOutboxOnce();
      expect(remote.calls, calls);
      expect(await db.outboxCount(), 0);
    }

    test('a turn given away is theirs at once, and mine again when taken back',
        () async {
      await seedServer([_current('c1', next: 'u2')]);
      remote.offline = true;
      await repo.handTurnOfflineFirst('c1', 'u2', groupId: _groupId, me: 'u1');

      var c = (await cached()).single;
      expect(c.assignedToMe, isFalse);
      expect(c.pendingAssignment?.userId, 'u2');
      expect(c.pendingAssignment?.handedFrom, 'u1');
      expect(c.pendingAssignment?.handedReason, 'given');
      expect(c.nextAssigneeUserId, 'u1',
          reason: 'who took it has done their own next one');

      await repo.handTurnOfflineFirst('c1', 'u1', groupId: _groupId, me: 'u1');
      c = (await cached()).single;
      expect(c.assignedToMe, isTrue);
      expect(c.pendingAssignment?.handedFrom, isNull);
      await sent(['hand:c1:u2', 'hand:c1:u1']);
    });

    test('done by a housemate counts as theirs', () async {
      await seedServer([_current('c1')]);
      remote.offline = true;
      await repo.completeOfflineFirst('c1', groupId: _groupId, doneBy: 'u2');
      final turn = (await cached()).single.pendingAssignment!;
      expect((turn.status, turn.completedBy), ('completed', 'u2'));
      await sent(['complete:c1:u2']);
    });

    test('a yes to an offer changes the plan here, a no only puts it away',
        () async {
      const rarer = ChoreOffer(kind: 'rhythm', everyDays: 14, times: 4);
      await seedServer([_current('c1', offer: rarer)]);
      remote.offline = true;
      final c = (await cached()).single;
      await repo.answerOfferOfflineFirst(c.chore, c.offer!,
          yes: true, me: 'u1');
      final after = (await cached()).single;
      expect(after.offer, isNull);
      expect(
          (after.chore.frequency, after.chore.periodInterval), ('weekly', 2));
      await sent(['yes:c1:rhythm']);
    });

    test('put away and taken up again', () async {
      await seedServer([_current('c1')]);
      remote.offline = true;
      await repo.setActiveOfflineFirst((await cached()).single.chore,
          active: false);
      expect((await cached()).single.chore.isActive, isFalse);
      await repo.setActiveOfflineFirst((await cached()).single.chore,
          active: true);
      expect((await cached()).single.chore.isActive, isTrue);
      await sent(['active:c1:false', 'active:c1:true']);
    });
  });

  test('a far reschedule re-buckets the cached chore as later', () async {
    await seedServer([_current('c1')]);
    await repo.rescheduleOfflineFirst(
        'c1', DateTime.now().add(const Duration(days: 5)),
        groupId: _groupId);
    final raw =
        jsonDecode((await db.getCurrentChoresOnce(_groupId))!.choresJson)
            as List;
    expect((raw.single as Map)['due_status'], 'later');
  });
}

/// Runs [onCreate] while a create's POST is in flight.
class _DeleteDuringCreate extends _RecordingChoreService {
  _DeleteDuringCreate(_RecordingChoreService base) {
    createdChoreId = base.createdChoreId;
  }

  late Future<void> Function() onCreate;

  @override
  Future<Chore> createChore(CreateChoreRequest req,
      {String? idempotencyKey}) async {
    final created =
        await super.createChore(req, idempotencyKey: idempotencyKey);
    await onCreate();
    return created;
  }
}
