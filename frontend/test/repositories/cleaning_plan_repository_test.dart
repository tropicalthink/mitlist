import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/cleaning_models.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/services/chore_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/utils/calendar_days.dart';
import 'package:mitlist/utils/cleaning_part.dart';
import 'package:mitlist/utils/cleaning_part_deferred.dart' as web;
import 'package:mitlist/utils/cleaning_plan.dart';

import '../support/fakes.dart';

const _group = 'g1', _plan = 'aaaaaaaa-0000-4000-8000-000000000001';
const _kitchen = 'aaaaaaaa-0000-4000-8000-00000000000a',
    _bath = 'aaaaaaaa-0000-4000-8000-00000000000b',
    _floors = 'aaaaaaaa-0000-4000-8000-00000000000c';
const _stove = 'aaaaaaaa-0000-4000-8000-0000000000a1',
    _sink = 'aaaaaaaa-0000-4000-8000-0000000000a2';

DateTime _day(int ahead) {
  final now = DateTime.now();
  return addDays(DateTime(now.year, now.month, now.day), ahead);
}

/// Answers what it is told to and writes down what it is sent.
class _Server extends FakeChoreService {
  final calls = <String>[];
  bool offline = false;

  /// The chores that went into the last plan saved.
  Object? took;

  /// What the changes whose call starts with the key are answered with.
  final answers = <String, int>{};
  Object? chores = const <dynamic>[];

  void _write(String call) {
    if (offline) throw Exception('offline');
    for (final MapEntry(:key, :value) in answers.entries) {
      if (call.startsWith(key)) {
        throw apiException(fakeDioException(statusCode: value));
      }
    }
    calls.add(call);
  }

  @override
  Future<List<CurrentChore>> listCurrentChores(String groupId,
      {int limit = 100, int offset = 0, int dueSoonDays = 7}) async {
    if (offline) throw Exception('offline');
    return ChoreService.readCurrentChores(chores);
  }

  @override
  Future<void> saveCleaningPlan(String id, Map<String, dynamic> changes,
      {String? idempotencyKey}) async {
    _write('save ${changes.keys.toList()..sort()}');
    took = changes['takes'];
  }

  @override
  Future<void> stopCleaningPlan(String id, {String? idempotencyKey}) async =>
      _write('stop');

  @override
  Future<void> swapCleaningWeek(String planId, Map<String, dynamic> swap,
          {bool undo = false, String? idempotencyKey}) async =>
      _write('${undo ? 'unswap' : 'swap'} ${swap['a']} ${swap['b']}');

  @override
  Future<ChoreSubtask> updateSubtask(String subtaskId,
      {String? title,
      bool? completed,
      int? position,
      String? assignmentId,
      DateTime? tickedAt,
      String? idempotencyKey}) async {
    _write('tick $subtaskId $assignmentId');
    return ChoreSubtask(id: subtaskId, choreId: _kitchen, title: '');
  }

  @override
  Future<void> completeChore(String id,
          {String? notes,
          String? doneBy,
          String? assignmentId,
          DateTime? completedAt,
          String? idempotencyKey}) async =>
      _write('done $id $assignmentId');
}

class _Unreachable implements CleaningPart {
  @override
  bool get here => false;
  @override
  Future<void> bring() async => throw Exception('no network');
  @override
  void turnOver(List<dynamic> entries, DateTime now) {}
  @override
  bool apply(List<dynamic> entries, String type, Map<String, dynamic> payload,
          DateTime now) =>
      false;
  @override
  Map<String, dynamic>? kept(List<dynamic> entries) => null;
}

Map<String, dynamic> _made({int on = -2, int swaps = 5, List<String>? takes}) =>
    {
      'every_weeks': 1,
      'share': false,
      'everyone': true,
      'people': ['ana', 'ben', 'cem', 'dee'],
      'week_on': cleaningDate(_day(on)),
      'swaps_on': cleaningDate(_day(swaps)),
      'areas': [
        {
          'id': _kitchen,
          'name': 'Kitchen',
          'position': 0,
          'parts': [
            {'id': _stove, 'title': 'Stove', 'position': 0},
            {'id': _sink, 'title': 'Sink', 'position': 1},
          ]
        },
        {'id': _bath, 'name': 'Bathroom', 'position': 1},
        {'id': _floors, 'name': 'Floors', 'position': 2},
      ],
      if (takes != null) 'takes': takes,
    };

Map<String, dynamic> _chore(String id, {String? due}) => {
      'chore': {
        'id': id,
        'group_id': _group,
        'name': id,
        'is_active': true,
        'frequency': 'weekly',
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      },
      'pending_assignment': {
        'id': 'turn-$id',
        'chore_id': id,
        'user_id': 'ana',
        'due_date': due ?? _day(1).toUtc().toIso8601String(),
        'assigned_at': '2026-01-01T00:00:00Z',
      },
    };

void main() {
  late AppDatabase db;
  late _Server server;
  late ChoreRepository repo;

  setUp(() {
    db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    server = _Server();
    // Nothing goes out by itself: each test says when.
    repo = ChoreRepository(db: db, remote: server, onLocalWrite: () {});
  });
  tearDown(() => db.close());

  Future<List<CurrentChore>> chores() => repo.getCurrentChoresOnce(_group);
  Future<CleaningPlan?> plan() async => cleaningPlanOf(await chores());
  Future<Map<String, String>> who() async => {
        for (final c in await chores())
          if (c.isArea)
            c.chore.name: c.pendingAssignment?.holders.join('+') ?? '-',
      };
  Future<CurrentChore> kitchen() async =>
      (await chores()).firstWhere((c) => c.chore.id == _kitchen);
  Future<List<String>> queued() async =>
      [for (final op in await db.select(db.outboxOps).get()) op.type];
  String turn(DateTime on) => cleaningTurnId(_kitchen, on);

  test('made offline it is there at once, and goes out before what is done',
      () async {
    server.chores = [_chore('clean the kitchen')];
    await repo.refreshCurrentChores(_group);
    server.offline = true;
    await repo.saveCleaningPlan(
        _group, _plan, _made(takes: ['clean the kitchen']));

    expect(await who(), {'Kitchen': 'ana', 'Bathroom': 'ben', 'Floors': 'cem'});
    final next = (await plan())!.week(1).holders;
    expect(next.values, [
      ['dee'],
      ['ana'],
      ['ben']
    ]);
    final rests = (await chores()).first.chore;
    expect((rests.isActive, rests.restsInPlan), (false, _plan));

    final area = await kitchen();
    await repo.tickSubtaskOfflineFirst(area.chore, _stove, true, me: 'ana');
    await repo.completeOfflineFirst(_kitchen, groupId: _group);
    expect((await kitchen()).pendingAssignment!.status, 'completed');

    // The server is busy: nothing about the areas overtakes the plan.
    server
      ..offline = false
      ..answers['save'] = 503;
    await repo.drainOutboxOnce();
    expect(server.calls, isEmpty);
    expect(await queued(),
        ['saveCleaningPlan', 'updateChoreSubtask', 'completeChore']);
  });

  // It was sent with the id only this phone knew, and refused for good: the
  // whole plan was lost with a chore nobody has any more.
  test('a chore made and deleted before it was sent does not go into it',
      () async {
    server.offline = true;
    Future<String> made(String name) async => (await repo.createOfflineFirst(
            CreateChoreRequest(groupId: _group, name: name)))
        .chore
        .id;
    final gone = await made('Clean the kitchen'), stays = await made('Mop');
    await repo.saveCleaningPlan(_group, _plan, _made(takes: [gone, stays]));
    await repo.deleteOfflineFirst(gone, groupId: _group);
    server
      ..offline = false
      ..createdChoreId = 'mop';
    await repo.drainOutboxOnce();
    expect(await queued(), isEmpty);
    expect(server.took, ['mop']);
  });

  test('a plan waits for the chore that goes into it', () async {
    server.offline = true;
    final chore = await repo.createOfflineFirst(
        const CreateChoreRequest(groupId: _group, name: 'Mop'));
    await repo.saveCleaningPlan(_group, _plan, _made(takes: [chore.chore.id]));
    // The server does not take the chore yet.
    server.offline = false;
    await repo.drainOutboxOnce();
    expect(server.took, isNull);
    expect(await queued(), ['createChore', 'saveCleaningPlan']);
  });

  test('what waits for a refused plan waits with it', () async {
    await repo.saveCleaningPlan(_group, _plan, _made());
    final area = await kitchen();
    await repo.tickSubtaskOfflineFirst(area.chore, _stove, true, me: 'ana');
    server.answers['save'] = 400;
    await repo.drainOutboxOnce();
    expect(server.calls, isEmpty);
    expect(await queued(), ['saveCleaningPlan', 'updateChoreSubtask']);
  });

  test('somebody else made a plan first: theirs stands', () async {
    await repo.saveCleaningPlan(_group, _plan, _made());
    await repo.completeOfflineFirst(_kitchen, groupId: _group);
    server
      ..answers['save'] = 409
      ..answers['done'] = 404;
    await repo.drainOutboxOnce();
    expect(await queued(), isEmpty);
    expect(await plan(), isNull);
  });

  test('a queued change shows over what the server says', () async {
    server.offline = true;
    await repo.saveCleaningPlan(_group, _plan, _made());
    server.offline = false;
    await repo.refreshCurrentChores(_group);
    expect(await who(), {'Kitchen': 'ana', 'Bathroom': 'ben', 'Floors': 'cem'});
    expect((await plan())!.areas.map((a) => a.id), [_kitchen, _bath, _floors]);
  });

  test('a week that ended while the phone was offline is not shown as this one',
      () async {
    await repo.saveCleaningPlan(_group, _plan, _made(on: -9, swaps: -2));
    // Two days into the week after.
    final now = await plan();
    expect((now!.weekOn, now.swapsOn, now.nextNo), (_day(-2), _day(5), 2));
    expect(await who(), {'Kitchen': 'dee', 'Bathroom': 'ana', 'Floors': 'ben'});
    expect(now.area(_kitchen)!.undone, isTrue);
    expect(now.area(_kitchen)!.left, [_stove, _sink]);
    final area = await kitchen();
    expect(area.pendingAssignment!.id, turn(_day(-2)));

    await repo.tickSubtaskOfflineFirst(area.chore, _stove, true, me: 'dee');
    expect((await kitchen()).ticked, 1);
    await repo.drainOutboxOnce();
    expect(server.calls.last, 'tick $_stove ${turn(_day(-2))}');
  });

  group('in a browser, where it is fetched first,', () {
    /// As a page that was just opened: nothing of it is there.
    void openPage() => cleaningPart = web.makeCleaningPart();
    final phone = cleaningPart;
    tearDown(() => cleaningPart = phone);

    test('nobody without a plan waits for it', () async {
      openPage();
      server.chores = [_chore('bins')];
      await repo.refreshCurrentChores(_group);
      expect(await repo.watchCurrentChores(_group).first, hasLength(1));
      expect(await chores(), hasLength(1));
      expect(cleaningPart.here, isFalse);
    });

    test('a plan that is kept brings it, and its week is the one it is now',
        () async {
      await repo.saveCleaningPlan(_group, _plan, _made(on: -9, swaps: -2));
      await db.customStatement('DELETE FROM outbox_ops');
      openPage();
      final shown = await repo.watchCurrentChores(_group).first;
      expect(cleaningPlanOf(shown)!.weekOn, _day(-2));
      expect(cleaningPart.here, isTrue);
      openPage();
      expect((await plan())!.weekOn, _day(-2));
    });

    test('a change still on its way shows over what the server says', () async {
      await repo.saveCleaningPlan(_group, _plan, _made());
      openPage();
      await repo.refreshCurrentChores(_group);
      expect(
          await who(), {'Kitchen': 'ana', 'Bathroom': 'ben', 'Floors': 'cem'});
    });

    test('the first plan of a household is made with it', () async {
      openPage();
      await repo.saveCleaningPlan(_group, _plan, _made());
      expect((await plan())!.areas, hasLength(3));
      openPage();
      expect(await repo.stopCleaningPlan(_group, _plan), isNotNull);
      expect(await plan(), isNull);
    });

    test('one that cannot be fetched leaves the chores readable', () async {
      await repo.saveCleaningPlan(_group, _plan, _made());
      cleaningPart = _Unreachable();
      expect(await repo.watchCurrentChores(_group).first, hasLength(3));
      expect((await plan())!.areas, hasLength(3));
      await expectLater(repo.stopCleaningPlan(_group, _plan), throwsException);
      expect(await queued(), ['saveCleaningPlan']);
    });
  });

  test('a tick of last week is not one of this week', () async {
    await repo.saveCleaningPlan(_group, _plan, _made());
    final area = await kitchen();
    await repo.tickSubtaskOfflineFirst(area.chore, _stove, true, me: 'ana');
    // The server is a week further already.
    final entries = <dynamic>[
      for (final c in await chores())
        {
          'chore': c.chore.toJson(),
          'pending_assignment': {
            'id': cleaningTurnId(c.chore.id, _day(5)),
            'chore_id': c.chore.id,
            'user_id': 'ben',
            'week_on': cleaningDate(_day(5)),
            'assigned_at': '2026-01-01T00:00:00Z',
          },
          'subtasks': [
            for (final s in c.subtasks!) {...s.toJson()}..remove('completed'),
          ],
        },
    ];
    server
      ..chores = {
        'chores': entries,
        'cleaning_plan': (await plan())!
            .copyWith(weekOn: _day(5), swapsOn: _day(12))
            .toJson(),
      }
      ..answers['save'] = 503;
    await repo.refreshCurrentChores(_group);
    expect((await kitchen()).ticked, 0);
  });

  test('two change places this week, and back', () async {
    await repo.saveCleaningPlan(_group, _plan, _made());
    final swap = CleaningSwap(id: 's1', weekOn: _day(-2), a: 'ana', b: 'ben');
    await repo.swapCleaningWeek(_group, _plan, swap.toJson());
    expect(await who(), {'Kitchen': 'ben', 'Bathroom': 'ana', 'Floors': 'cem'});
    await repo.swapCleaningWeek(_group, _plan, swap.toJson(), undo: true);
    expect(await who(), {'Kitchen': 'ana', 'Bathroom': 'ben', 'Floors': 'cem'});

    final later = CleaningSwap(id: 's2', weekOn: _day(5), a: 'dee', b: 'cem');
    final before = (await plan())!.week(1);
    await repo.swapCleaningWeek(_group, _plan, later.toJson());
    final after = (await plan())!.week(1);
    expect(after.of('dee'), before.of('cem'));
    expect(after.of('cem'), before.of('dee'));
    await repo.drainOutboxOnce();
    expect(server.calls.skip(1),
        ['swap ana ben', 'unswap ana ben', 'swap dee cem']);
  });

  test('changed: this week stays, new areas wait, old ones go', () async {
    await repo.saveCleaningPlan(_group, _plan, _made());
    const garden = 'aaaaaaaa-0000-4000-8000-00000000000d';
    await repo.saveCleaningPlan(_group, _plan, {
      'areas': [
        {'id': garden, 'name': 'Garden', 'position': 0},
        {'id': _kitchen, 'name': 'Our kitchen', 'position': 1},
      ],
      'removed_areas': [_bath],
      'removed_parts': [_sink],
      'people': ['ben', 'cem', 'dee', 'ana'],
      'next_no': 0,
    });
    expect(await who(), {'Our kitchen': 'ana', 'Floors': 'cem', 'Garden': '-'});
    final now = (await plan())!;
    expect(now.areas.map((a) => a.id), [garden, _kitchen, _floors]);
    expect((await kitchen()).subtasks!.map((s) => s.title), ['Stove']);
    expect(now.week(1).holders.values.expand((h) => h).toSet(), hasLength(3));
  });

  test('stopped, the chores that rested are back; and it starts again',
      () async {
    server.chores = [
      _chore('clean the kitchen', due: _day(-20).toUtc().toIso8601String()),
    ];
    await repo.refreshCurrentChores(_group);
    await repo.saveCleaningPlan(
        _group, _plan, _made(takes: ['clean the kitchen']));
    await repo.completeOfflineFirst(_kitchen, groupId: _group);

    final kept = await repo.stopCleaningPlan(_group, _plan);
    expect(await plan(), isNull);
    expect(await chores(), hasLength(1));
    final back = (await chores()).single;
    expect((back.chore.isActive, back.chore.restsInPlan), (true, null));
    expect(back.pendingAssignment!.dueDate!.isBefore(_day(0)), isFalse);

    await repo.startCleaningPlanAgain(_group, _plan, kept!);
    expect(await who(), {'Kitchen': 'ana', 'Bathroom': 'ben', 'Floors': 'cem'});
    expect((await kitchen()).pendingAssignment!.status, 'completed');
    expect((await chores()).first.chore.isActive, isFalse);
    await repo.drainOutboxOnce();
    expect(server.calls.last, 'save [group_id]');
  });
}
