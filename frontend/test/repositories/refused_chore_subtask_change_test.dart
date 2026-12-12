import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fakes.dart';

// A subtask tick or delete the server refused (a 4xx: not allowed, say)
// changed nothing there. It waits in the sync sheet for Retry or Discard, and
// meanwhile the chore shows its subtasks as the server holds them. A subtask
// added on this device has no server copy: it shows even when its add was
// refused. A Retry that gets through shows the change again.

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

const _choreId = 'server-chore-1';

Exception _forbidden(String path) {
  final options = RequestOptions(path: path);
  return apiException(DioException(
    requestOptions: options,
    response: Response(requestOptions: options, statusCode: 403),
    type: DioExceptionType.badResponse,
  ));
}

/// The subtask endpoints, refusing every write while [refuse] is set.
class _Subtasks extends FakeChoreService {
  bool refuse = true;
  final subtasks = <String, ChoreSubtask>{
    'server-sub-1': ChoreSubtask(
      id: 'server-sub-1',
      choreId: _choreId,
      title: 'Wipe the sink',
      completed: false,
      position: 0,
      createdAt: DateTime.utc(2026, 11, 1),
      updatedAt: DateTime.utc(2026, 11, 1),
    ),
  };

  @override
  Future<List<ChoreSubtask>> listSubtasks(String choreId) async =>
      subtasks.values.where((s) => s.choreId == choreId).toList();

  @override
  Future<ChoreSubtask> createSubtask(String choreId, String title,
      {String? idempotencyKey}) async {
    if (refuse) throw _forbidden('/chores/$choreId/subtasks');
    final id = 'server-sub-${subtasks.length + 1}';
    return subtasks[id] = ChoreSubtask(
      id: id,
      choreId: choreId,
      title: title,
      completed: false,
      position: subtasks.length,
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 1),
    );
  }

  @override
  Future<ChoreSubtask> updateSubtask(String subtaskId,
      {String? title,
      bool? completed,
      int? position,
      String? idempotencyKey}) async {
    if (refuse) throw _forbidden('/chores/subtasks/$subtaskId');
    final s = subtasks[subtaskId]!;
    return subtasks[subtaskId] = ChoreSubtask(
      id: s.id,
      choreId: s.choreId,
      title: title ?? s.title,
      completed: completed ?? s.completed,
      position: position ?? s.position,
      createdAt: s.createdAt,
      updatedAt: DateTime.utc(2026, 12, 2),
    );
  }

  @override
  Future<void> deleteSubtask(String subtaskId, {String? idempotencyKey}) async {
    if (refuse) throw _forbidden('/chores/subtasks/$subtaskId');
    subtasks.remove(subtaskId);
  }
}

void main() {
  late AppDatabase db;
  late _Subtasks remote;
  late ChoreRepository chores;

  setUp(() async {
    db = _memoryDb();
    remote = _Subtasks();
    chores = ChoreRepository(db: db, remote: remote, onLocalWrite: () {});
    await chores.loadSubtasks(_choreId);
  });

  tearDown(() => db.close());

  /// Sends the queue; the server refuses the one change in it.
  Future<void> refused() async {
    await chores.drainOutboxOnce();
    expect(await db.outboxFailedCount(), 1, reason: 'in the sync sheet');
  }

  /// Retry on the failed change, as the sync sheet's Retry does, and the
  /// drain that sends it.
  Future<void> retry() async {
    remote.refuse = false;
    await db.resetFailedOutboxOps();
    await chores.drainOutboxOnce();
    expect(await db.outboxCount(), 0,
        reason: 'the retried change went through');
  }

  test('a refused tick shows the subtask open; a Retry shows it ticked',
      () async {
    await chores.toggleSubtaskOfflineFirst(_choreId, 'server-sub-1', true);
    expect((await chores.getCachedSubtasks(_choreId)).single.completed, isTrue,
        reason: 'shown while on its way');
    await refused();

    expect((await chores.loadSubtasks(_choreId)).single.completed, isFalse);

    await retry();
    expect((await chores.getCachedSubtasks(_choreId)).single.completed, isTrue);
  });

  test('a refused delete shows the subtask again; a Retry takes it away',
      () async {
    await chores.deleteSubtaskOfflineFirst(_choreId, 'server-sub-1');
    expect(await chores.getCachedSubtasks(_choreId), isEmpty);
    await refused();

    expect((await chores.loadSubtasks(_choreId)).map((s) => s.title),
        ['Wipe the sink']);

    await retry();
    expect(await chores.getCachedSubtasks(_choreId), isEmpty);
  });

  test('a subtask added here whose add was refused still shows', () async {
    await chores.addSubtaskOfflineFirst(_choreId, 'Descale the kettle');
    await refused();

    expect((await chores.loadSubtasks(_choreId)).map((s) => s.title),
        ['Wipe the sink', 'Descale the kettle']);
  });
}
