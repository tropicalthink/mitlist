import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/services/api_error_mapper.dart';

import 'fakes.dart';

/// A server with one household's chores that keeps turns, subtasks and
/// thanks as ours does: a turn that ends clears its ticks and its undo puts
/// them back. [older] is one from before that, whose chores come without
/// subtasks and whose ticks stay.
class ChoreServer extends FakeChoreService {
  ChoreServer({this.older = false, this.me = 'ana'});

  final bool older;

  /// Who asks.
  final String me;
  bool offline = false;

  /// Writes answered with this status and not done.
  int? refuse;

  final Map<String, ServerChore> chores = {};
  final List<String> calls = [];
  int _made = 0;

  ServerChore add(String id,
          {String? name, List<String> subtasks = const []}) =>
      chores[id] = ServerChore(id, name ?? id)
        ..subtasks.addAll([
          for (final (i, title) in subtasks.indexed)
            ServerSubtask('$id-part-${i + 1}', title),
        ]);

  void _write(String call) {
    if (offline) throw Exception('offline');
    if (refuse case final status?) {
      throw apiException(fakeDioException(statusCode: status));
    }
    calls.add(call);
  }

  Never _answer(int status) =>
      throw apiException(fakeDioException(statusCode: status));

  ServerChore _chore(String id) => chores[id] ?? _answer(404);

  @override
  Future<List<CurrentChore>> listCurrentChores(String groupId,
      {int limit = 100, int offset = 0, int dueSoonDays = 7}) async {
    if (offline) throw Exception('offline');
    return [
      for (final c in chores.values)
        CurrentChore.fromJson(c.toJson(groupId, me: me, older: older)),
    ];
  }

  @override
  Future<Chore> createChore(CreateChoreRequest req,
      {String? idempotencyKey}) async {
    _write('create ${req.name}');
    final id = 'chore-${++_made}';
    add(id, name: req.name);
    return Chore.fromJson(
        (chores[id]!.toJson(req.groupId, me: me)['chore'] as Map)
            .cast<String, dynamic>());
  }

  @override
  Future<void> deleteChore(String id, {String? idempotencyKey}) async {
    _write('delete $id');
    chores.remove(id);
  }

  @override
  Future<void> completeChore(String id,
      {String? notes,
      String? doneBy,
      String? assignmentId,
      DateTime? completedAt,
      String? idempotencyKey}) async {
    _write('complete $id');
    final chore = _chore(id);
    if (assignmentId != null && assignmentId != chore.turn) _answer(409);
    chore.finish(doneBy ?? me, older: older);
  }

  @override
  Future<void> undoLastChoreExecution(String id,
      {String? assignmentId, String? idempotencyKey}) async {
    _write('undo $id');
    final chore = _chore(id);
    if (chore.done.lastOrNull?.turn != assignmentId) _answer(409);
    chore.reopen(older: older);
  }

  @override
  Future<List<ChoreSubtask>> listSubtasks(String choreId) async {
    if (offline) throw Exception('offline');
    calls.add('subtasks $choreId');
    return [
      for (final (i, s) in _chore(choreId).subtasks.indexed)
        ChoreSubtask.fromJson(
            {...s.toJson(), 'chore_id': choreId, 'position': i}),
    ];
  }

  @override
  Future<ChoreSubtask> createSubtask(String choreId, String title,
      {String? idempotencyKey}) async {
    _write('part $choreId $title');
    final chore = _chore(choreId);
    final made = ServerSubtask('part-${++_made}', title);
    chore.subtasks.add(made);
    return ChoreSubtask.fromJson({
      ...made.toJson(),
      'chore_id': choreId,
      'position': chore.subtasks.length - 1,
    });
  }

  (ServerChore, ServerSubtask) _part(String id) {
    for (final c in chores.values) {
      for (final s in c.subtasks) {
        if (s.id == id) return (c, s);
      }
    }
    _answer(404);
  }

  @override
  Future<ChoreSubtask> updateSubtask(String subtaskId,
      {String? title,
      bool? completed,
      int? position,
      String? assignmentId,
      DateTime? tickedAt,
      String? idempotencyKey}) async {
    _write([
      'part $subtaskId',
      if (title != null) title,
      if (completed != null) completed ? 'ticked' : 'open',
    ].join(' '));
    final (chore, part) = _part(subtaskId);
    if (!older && assignmentId != null && assignmentId != chore.turn) {
      _answer(409);
    }
    if (title != null) part.title = title;
    if (completed != null) {
      part
        ..completed = completed
        ..by = completed ? me : null
        ..at = completed ? tickedAt ?? DateTime.now() : null;
    }
    return ChoreSubtask.fromJson(
        {...part.toJson(), 'chore_id': chore.id, 'position': 0});
  }

  @override
  Future<void> deleteSubtask(String subtaskId, {String? idempotencyKey}) async {
    _write('drop $subtaskId');
    final (chore, part) = _part(subtaskId);
    chore.subtasks.remove(part);
  }

  @override
  Future<void> orderSubtasks(String choreId, List<String> subtaskIds,
      {String? idempotencyKey}) async {
    _write('order ${subtaskIds.join(' ')}');
    final chore = _chore(choreId);
    chore.subtasks.sort(
        (a, b) => subtaskIds.indexOf(a.id).compareTo(subtaskIds.indexOf(b.id)));
  }

  @override
  Future<void> thank(String choreId, String turnId,
      {required bool thanks, String? idempotencyKey}) async {
    _write('${thanks ? 'thank' : 'unthank'} $turnId');
    final done = _chore(choreId).done.where((d) => d.turn == turnId);
    if (done.isEmpty) _answer(404);
    if (done.single.by == me) _answer(400);
    done.single.thanks.remove(me);
    if (thanks) done.single.thanks.add(me);
  }
}

class ServerChore {
  ServerChore(this.id, this.name);

  final String id;
  final String name;
  final List<ServerSubtask> subtasks = [];

  /// The open turn, whose it is, and the ones done, oldest first.
  int _turns = 1;
  String holder = 'ana';
  String get turn => '$id-turn-$_turns';
  final List<ServerDone> done = [];

  void finish(String by, {bool older = false, DateTime? on}) {
    done.add(ServerDone(turn, by, holder, on ?? DateTime.now(), [
      for (final s in subtasks)
        if (s.completed) (s.id, s.by, s.at),
    ]));
    _turns++;
    if (older) return;
    for (final s in subtasks) {
      s
        ..completed = false
        ..by = null
        ..at = null;
    }
  }

  void reopen({bool older = false}) {
    final last = done.removeLast();
    _turns--;
    holder = last.holder;
    if (older) return;
    for (final s in subtasks) {
      final tick = last.ticks.where((t) => t.$1 == s.id).firstOrNull;
      s
        ..completed = tick != null
        ..by = tick?.$2
        ..at = tick?.$3;
    }
  }

  Map<String, dynamic> toJson(String groupId,
      {required String me, bool older = false}) {
    final last = done.lastOrNull;
    return {
      'chore': {
        'id': id,
        'group_id': groupId,
        'name': name,
        'frequency': 'weekly',
        'is_active': true,
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      },
      'pending_assignment': {
        'id': turn,
        'chore_id': id,
        'user_id': holder,
        'status': 'pending',
        'due_date': DateTime.now().toUtc().toIso8601String(),
        'assigned_at': '2026-01-01T00:00:00Z',
      },
      'last_assignment': last == null
          ? null
          : {
              'id': last.turn,
              'chore_id': id,
              'user_id': last.holder,
              'completed_by': last.by,
              'status': 'completed',
              'due_date': last.on.toUtc().toIso8601String(),
              'assigned_at': '2026-01-01T00:00:00Z',
              'completed_at': last.on.toUtc().toIso8601String(),
            },
      'due_status': 'due_today',
      'assigned_to_me': holder == me,
      'marks': [
        for (final d in done)
          {
            'by': d.by,
            'on': d.on.toIso8601String().substring(0, 10),
            if (!older) 'id': d.turn,
            if (!older && d.by != d.holder) 'for': d.holder,
            if (!older && d.thanks.isNotEmpty) 'thanks': [...d.thanks],
          },
      ],
      if (!older) 'subtasks': [for (final s in subtasks) s.toJson()],
    };
  }
}

class ServerDone {
  ServerDone(this.turn, this.by, this.holder, this.on, this.ticks);

  final String turn;
  final String by;
  final String holder;
  final DateTime on;
  final List<(String, String?, DateTime?)> ticks;
  final List<String> thanks = [];
}

class ServerSubtask {
  ServerSubtask(this.id, this.title);

  final String id;
  String title;
  bool completed = false;
  String? by;
  DateTime? at;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        if (completed) 'completed': true,
        if (by != null) 'ticked_by': by,
        if (at != null) 'ticked_at': at!.toUtc().toIso8601String(),
      };
}
