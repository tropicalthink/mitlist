import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/cleaning_models.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/services/chore_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/utils/calendar_days.dart';
import 'package:mitlist/utils/cleaning_plan.dart';

import 'fakes.dart';
import 'memory_db.dart';

/// Answers the household's chores; whatever is changed stays on the device.
class _Kept extends FakeChoreService {
  _Kept(this.chores);
  final List<dynamic> chores;

  @override
  Future<List<CurrentChore>> listCurrentChores(String groupId,
          {int limit = 100, int offset = 0, int dueSoonDays = 7}) async =>
      ChoreService.readCurrentChores(chores);
}

/// A household and its cleaning plan as this device keeps them, over the
/// app's own repository and database. Nothing is sent.
class CleaningHome {
  CleaningHome({
    required this.living,
    this.groupId = '11111111-1111-1111-1111-111111111111',
    this.chores = const [],
  });

  final List<String> living;
  final String groupId;

  /// What it has beside its areas, as the server tells it ([choreJson]).
  final List<Map<String, dynamic>> chores;

  static const plan = 'aaaaaaaa-0000-4000-8000-000000000001';

  /// The areas most homes here have, in the order of the plan.
  static const areas = {
    'Kitchen': ['Worktops', 'Stove', 'Sink', 'Bin'],
    'Bathroom': ['Washbasin', 'Shower', 'Toilet'],
    'Floors': ['Vacuum', 'Mop'],
    'Living room': ['Tidy up', 'Dust'],
  };

  late final AppDatabase db = memoryDb();
  late final ChoreRepository repo =
      ChoreRepository(db: db, remote: _Kept(chores), onLocalWrite: () {});

  static DateTime day(int ahead) {
    final now = DateTime.now();
    return addDays(DateTime(now.year, now.month, now.day), ahead);
  }

  /// The id of the area at [i], and of what is at [part] in it.
  static String area(int i) =>
      'aaaaaaaa-0000-4000-8000-0000000000${_hex(10 + i)}';
  static String part(int i, int part) =>
      'aaaaaaaa-0000-4000-8000-00000000${_hex(10 + i)}${_hex(part)}';
  static String _hex(int n) => n.toRadixString(16).padLeft(2, '0');

  /// Has the household on the device; with [areas] it has a plan, whose open
  /// week began [ago] days ago and is [days] long.
  Future<void> open({
    Map<String, List<String>> areas = areas,
    int ago = 2,
    int days = 7,
    int every = 1,
    bool share = false,
    List<String>? people,
    List<MemberAway> away = const [],
    List<String> takes = const [],
  }) async {
    await repo.refreshCurrentChores(groupId);
    if (areas.isEmpty) return;
    await repo.saveCleaningPlan(groupId, plan, {
      'every_weeks': every,
      'share': share,
      'everyone': people == null,
      'people': people ?? living,
      'next_no': 1,
      'week_on': cleaningDate(day(-ago)),
      'swaps_on': cleaningDate(day(days - ago)),
      'areas': [
        for (final (i, MapEntry(key: name, value: parts))
            in areas.entries.indexed)
          {
            'id': area(i),
            'name': name,
            'position': i,
            'parts': [
              for (final (j, title) in parts.indexed)
                {'id': part(i, j), 'title': title, 'position': j},
            ],
          },
      ],
      if (takes.isNotEmpty) 'takes': takes,
    }, show: {
      'away': [
        for (final a in away)
          {
            'user_id': a.userId,
            'starts_on': cleaningDate(a.startsOn),
            'ends_on': cleaningDate(a.endsOn),
          },
      ],
    });
  }

  Future<List<CurrentChore>> read() => repo.getCurrentChoresOnce(groupId);

  Future<CleaningPlan?> readPlan() async => cleaningPlanOf(await read());

  /// Who has what in the open week.
  Future<Map<String, String>> who() async => {
        for (final c in await read())
          if (c.isArea)
            c.chore.name:
                (c.pendingAssignment ?? c.lastAssignment)?.holders.join('+') ??
                    '-',
      };

  Future<List<String>> queued() async =>
      [for (final op in await db.select(db.outboxOps).get()) op.type];
}

/// A chore as the server tells it, due in [due] days.
Map<String, dynamic> choreJson(
  String name, {
  String who = 'me',
  int due = 0,
  int every = 1,
  String frequency = 'weekly',
  List<String> parts = const [],
  String groupId = '11111111-1111-1111-1111-111111111111',
}) {
  final id = name.toLowerCase().replaceAll(' ', '-');
  final day = CleaningHome.day(due);
  return {
    'chore': {
      'id': id,
      'group_id': groupId,
      'name': name,
      'rotation_type': 'fixed',
      'frequency': frequency,
      'period_interval': every,
      'period_config': <String>[],
      'assignment_type': 'round-robin',
      'assignment_config': <String>[],
      'is_active': true,
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-01-01T00:00:00Z',
    },
    'pending_assignment': {
      'id': 'turn-$id',
      'chore_id': id,
      'user_id': who,
      'status': 'pending',
      'due_date':
          DateTime(day.year, day.month, day.day, 12).toUtc().toIso8601String(),
      'assigned_at': '2026-01-01T00:00:00Z',
    },
    'due_status': 'due_today',
    'assigned_to_me': who == 'me',
    'marks': <dynamic>[],
    'subtasks': [
      for (final (i, title) in parts.indexed)
        {'id': '$id-$i', 'title': title, 'position': i, 'completed': false},
    ],
  };
}
