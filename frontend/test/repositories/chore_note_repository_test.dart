import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/chore_server.dart';

// What the note on the Chores tab stands on: a chore's subtasks are to do
// again with each turn, an undo ticks them as they were, and a done turn can
// be thanked for. All of it shows at once, offline too, and nothing of it is
// asked for chore by chore.

const _home = 'g1';

void main() {
  late AppDatabase db;
  late ChoreServer server;
  late ChoreRepository repo;

  Future<void> start({bool older = false}) async {
    db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    addTearDown(db.close);
    server = ChoreServer(older: older)
      ..add('bath', subtasks: ['Sink', 'Shower', 'Floor']);
    repo = ChoreRepository(db: db, remote: server, onLocalWrite: () {});
    await repo.refreshCurrentChores(_home);
  }

  Future<CurrentChore> bath() async =>
      (await repo.getCachedChore(_home, 'bath'))!;

  /// "Sink ✓ ana, Shower, Floor"
  Future<String> parts([String id = 'bath']) async => [
        for (final s in (await repo.getCachedChore(_home, id))!.subtasks!)
          [s.title, if (s.completed) '✓ ${s.tickedBy}'].join(' '),
      ].join(', ');

  Future<void> tick(String part, [bool done = true]) async =>
      repo.tickSubtaskOfflineFirst((await bath()).chore, part, done, me: 'ana');

  Future<void> sync() async {
    await repo.drainOutboxOnce();
    expect(await db.outboxCount(), 0, reason: 'everything was taken');
  }

  group('subtasks', () {
    test('come with the household\'s chores, none of them asked for', () async {
      await start();
      expect(await parts(), 'Sink, Shower, Floor');
      expect(server.calls, isEmpty);
    });

    test('a tick says who and when, here at once and there', () async {
      await start();
      server.offline = true;
      await tick('bath-part-1');
      expect(await parts(), 'Sink ✓ ana, Shower, Floor');
      expect((await bath()).subtasks!.first.tickedAt, isNotNull);

      server.offline = false;
      await repo.refreshCurrentChores(_home);
      expect(await parts(), 'Sink ✓ ana, Shower, Floor',
          reason: 'a refresh before it is sent does not take it back');
      await sync();
      expect(server.calls, ['part bath-part-1 ticked']);
      expect(await parts(), 'Sink ✓ ana, Shower, Floor');
    });

    test('ticked and unticked before anything went out is one change',
        () async {
      await start();
      await tick('bath-part-1');
      await tick('bath-part-1', false);
      await tick('bath-part-1');
      await sync();
      expect(server.calls, ['part bath-part-1 ticked']);
    });

    test('done, the next turn has them all to do; undo ticks them again',
        () async {
      await start();
      await tick('bath-part-1');
      await tick('bath-part-3');
      await repo.completeOfflineFirst('bath', groupId: _home, doneBy: 'ana');
      expect(await parts(), 'Sink, Shower, Floor');

      await repo.undoOfflineFirst('bath', groupId: _home, me: 'ana');
      expect(await parts(), 'Sink ✓ ana, Shower, Floor ✓ ana');
      await sync();
      expect(server.calls, isNot(contains('complete bath')));
      expect(await parts(), 'Sink ✓ ana, Shower, Floor ✓ ana');
    });

    test('skipped, they are to do again as well', () async {
      await start();
      await tick('bath-part-1');
      await repo.skipOfflineFirst('bath', groupId: _home);
      expect(await parts(), 'Sink, Shower, Floor');
    });

    test('an undo after the Done went out shows at once, ticks and all',
        () async {
      await start();
      await tick('bath-part-2');
      await repo.completeOfflineFirst('bath', groupId: _home, doneBy: 'ana');
      await sync();
      server.chores['bath']!.holder = 'ben';
      await repo.refreshCurrentChores(_home);
      expect(await parts(), 'Sink, Shower, Floor');
      expect((await bath()).pendingAssignment!.id, 'bath-turn-2');

      server.offline = true;
      await repo.undoOfflineFirst('bath', groupId: _home, me: 'ana');
      var now = await bath();
      expect(now.pendingAssignment!.id, 'bath-turn-1');
      expect(now.pendingAssignment!.status, 'pending');
      expect(now.assignedToMe, isTrue);
      expect(now.marks, isEmpty);
      expect(await parts(), 'Sink, Shower ✓ ana, Floor');

      server.offline = false;
      await repo.refreshCurrentChores(_home);
      expect((await bath()).pendingAssignment!.id, 'bath-turn-1',
          reason: 'still so while the undo waits');
      await sync();
      now = await bath();
      expect(now.pendingAssignment!.id, 'bath-turn-1');
      expect(await parts(), 'Sink, Shower ✓ ana, Floor');
    });

    test('ticks after a Done here are the next turn\'s and go with its undo',
        () async {
      await start();
      server.offline = true;
      await tick('bath-part-1');
      await repo.completeOfflineFirst('bath', groupId: _home, doneBy: 'ana');
      await tick('bath-part-2');
      expect(await parts(), 'Sink, Shower ✓ ana, Floor');

      await repo.undoOfflineFirst('bath', groupId: _home, me: 'ana');
      expect(await parts(), 'Sink ✓ ana, Shower, Floor');
      server.offline = false;
      await sync();
      expect(server.calls, ['part bath-part-1 ticked']);
    });

    test('a tick for a turn a housemate finished meanwhile is dropped',
        () async {
      await start();
      server.offline = true;
      await tick('bath-part-1');
      server
        ..offline = false
        ..chores['bath']!.finish('ben');
      await repo.refreshCurrentChores(_home);
      expect(await parts(), 'Sink, Shower, Floor');
      await sync();
      expect(await parts(), 'Sink, Shower, Floor');
    });

    test('are made with the chore, in their order', () async {
      await start();
      server.offline = true;
      final made = await repo.createOfflineFirst(
        const CreateChoreRequest(groupId: _home, name: 'Kitchen'),
        subtasks: ['Hob', 'Oven'],
      );
      expect(await parts(made.chore.id), 'Hob, Oven');

      server.offline = false;
      await sync();
      expect(server.calls,
          ['create Kitchen', 'part chore-1 Hob', 'part chore-1 Oven']);
      await repo.refreshCurrentChores(_home);
      expect(await parts('chore-1'), 'Hob, Oven');
    });

    test('taking back the chore just made takes its subtasks with it',
        () async {
      await start();
      server.offline = true;
      final made = await repo.createOfflineFirst(
        const CreateChoreRequest(groupId: _home, name: 'Kitchen'),
        subtasks: ['Hob', 'Oven'],
      );
      await repo.deleteOfflineFirst(made.chore.id,
          groupId: _home, name: 'Kitchen');
      expect(await db.outboxCount(), 0);
    });

    test('an edit renames, adds, removes and orders them', () async {
      await start();
      await tick('bath-part-3');
      await repo.setSubtasksOfflineFirst(
        (await bath()).chore,
        lines: [
          (id: null, title: 'Mirror'),
          (id: 'bath-part-3', title: 'Floor and mat'),
          (id: 'bath-part-1', title: 'Sink'),
        ],
        removed: ['bath-part-2'],
      );
      const after = 'Mirror, Floor and mat ✓ ana, Sink';
      expect(await parts(), after);
      server.calls.clear();
      await sync();
      expect(server.calls, [
        'drop bath-part-2',
        'part bath Mirror',
        'part bath-part-3 Floor and mat ticked',
        'order part-1 bath-part-3 bath-part-1',
      ]);
      await repo.refreshCurrentChores(_home);
      expect(await parts(), after);
    });

    test('an edit that changes none of them sends nothing', () async {
      await start();
      await repo.setSubtasksOfflineFirst(
        (await bath()).chore,
        lines: [
          for (final s in (await bath()).subtasks!) (id: s.id, title: s.title),
        ],
      );
      expect(await db.outboxCount(), 0);
    });

    test('one a housemate added while the form was open stays', () async {
      await start();
      final before = await bath();
      server.chores['bath']!.subtasks.add(ServerSubtask('ben-1', 'Drain'));
      await repo.refreshCurrentChores(_home);
      await repo.setSubtasksOfflineFirst(
        before.chore,
        lines: [
          (id: 'bath-part-2', title: 'Shower'),
          (id: 'bath-part-1', title: 'Sink'),
        ],
        removed: ['bath-part-3'],
      );
      expect(await parts(), 'Shower, Sink, Drain');
      await sync();
      await repo.refreshCurrentChores(_home);
      expect(await parts(), 'Shower, Sink, Drain');
    });

    test('refused, they show as the server has them; one made here stays',
        () async {
      await start();
      server.refuse = 403;
      await tick('bath-part-1');
      await repo.addSubtaskOfflineFirst((await bath()).chore, 'Mirror');
      await repo.drainOutboxOnce();
      expect(await db.outboxFailedCount(), 2);
      await repo.refreshCurrentChores(_home);
      expect(await parts(), 'Sink, Shower, Floor, Mirror');

      server.refuse = null;
      await db.resetFailedOutboxOps();
      await sync();
      await repo.refreshCurrentChores(_home);
      expect(await parts(), 'Sink ✓ ana, Shower, Floor, Mirror');
    });

    test('one whose add was given up on goes from the chore', () async {
      await start();
      server.refuse = 403;
      await repo.addSubtaskOfflineFirst((await bath()).chore, 'Mirror');
      await repo.drainOutboxOnce();
      final op = (await db.select(db.outboxOps).get()).single;
      await db.deleteLocalEntity(op.entityType!, op.entityId!);
      expect(await parts(), 'Sink, Shower, Floor');
    });
  });

  group('an older server\'s subtasks', () {
    test('are read for one chore, and stay when a refresh leaves them out',
        () async {
      await start(older: true);
      expect((await bath()).subtasks, isNull);
      await repo.readSubtasks((await bath()).chore);
      expect(await parts(), 'Sink, Shower, Floor');
      expect((await bath()).sharesSubtasks, isFalse);
      await repo.refreshCurrentChores(_home);
      expect(await parts(), 'Sink, Shower, Floor');
    });

    test('stay ticked when the turn is done, as they do there', () async {
      await start(older: true);
      await repo.readSubtasks((await bath()).chore);
      await tick('bath-part-1');
      await repo.completeOfflineFirst('bath', groupId: _home, doneBy: 'ana');
      expect(await parts(), startsWith('Sink ✓'));
      await sync();
      await repo.readSubtasks((await bath()).chore);
      expect(await parts(), startsWith('Sink ✓'));
    });

    test('one refused, then sent again, shows', () async {
      await start(older: true);
      await repo.readSubtasks((await bath()).chore);
      server.refuse = 403;
      await tick('bath-part-1');
      await repo.drainOutboxOnce();
      await repo.readSubtasks((await bath()).chore);
      expect(await parts(), 'Sink, Shower, Floor');
      server.refuse = null;
      await db.resetFailedOutboxOps();
      await sync();
      expect(await parts(), startsWith('Sink ✓'));
    });
  });

  group('thanks', () {
    setUp(() async {
      await start();
      server.chores['bath']!.finish('ben');
      await repo.refreshCurrentChores(_home);
    });

    Future<List<String>> thanks() async => (await bath()).marks!.last.thanks;

    Future<void> thank(bool yes) async =>
        repo.thankOfflineFirst((await bath()).chore, 'bath-turn-1',
            thanks: yes, me: 'ana');

    test('show at once and arrive once', () async {
      server.offline = true;
      await thank(true);
      expect(await thanks(), ['ana']);
      server.offline = false;
      await repo.refreshCurrentChores(_home);
      expect(await thanks(), ['ana'], reason: 'replayed over an answer');
      await sync();
      expect(server.calls, ['thank bath-turn-1']);
      await repo.refreshCurrentChores(_home);
      expect(await thanks(), ['ana']);
    });

    test('taken back before they went out are no thanks', () async {
      await thank(true);
      await thank(false);
      expect(await thanks(), isEmpty);
      await sync();
      expect(server.calls, ['unthank bath-turn-1']);
      expect(server.chores['bath']!.done.single.thanks, isEmpty);
    });

    test('for a turn that was taken back meanwhile are dropped quietly',
        () async {
      await thank(true);
      server.chores['bath']!.reopen();
      await sync();
      expect(await db.outboxFailedCount(), 0);
    });

    test('do not keep an unsent Done from being taken back', () async {
      server.offline = true;
      await repo.completeOfflineFirst('bath', groupId: _home, doneBy: 'ana');
      await thank(true);
      await repo.undoOfflineFirst('bath', groupId: _home, me: 'ana');
      server.offline = false;
      await sync();
      expect(server.calls, ['thank bath-turn-1']);
    });
  });
}
