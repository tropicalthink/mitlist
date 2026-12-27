import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:logger/logger.dart';
import '../models/chore_models.dart';
import 'api_client.dart';
import 'api_error_mapper.dart';
import 'group_id_validator.dart';
import 'outbox_request.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ChoreService {
  final Dio _dio;
  final Logger _logger = Logger();
  ChoreService._(this._dio);
  static Future<ChoreService> create([Ref? ref]) async {
    final dio = resolveDio(ref);
    return ChoreService._(dio);
  }

  Future<Chore> createChore(CreateChoreRequest req,
      {String? idempotencyKey}) async {
    final body = req.toJson();
    try {
      try {
        final r = await _dio.post('/chores',
            data: body, options: outboxOptions(idempotencyKey));
        return Chore.fromJson(r.data);
      } on DioException catch (e) {
        if (!_refusedEffort(e, body)) rethrow;
        // A server from before effort refuses the unknown field: the chore
        // is saved without it. A fresh key, as the refusal is kept under
        // the first one.
        final r = await _dio.post('/chores',
            data: Map.of(body)..remove('effort'),
            options: outboxOptions(_withoutEffortKey(idempotencyKey)));
        return Chore.fromJson(r.data);
      }
    } on DioException catch (e) {
      _logger.e('Create chore failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  static bool _refusedEffort(DioException e, Map<String, dynamic> body) =>
      e.response?.statusCode == 400 && body.containsKey('effort');

  static String? _withoutEffortKey(String? key) =>
      key == null ? null : '$key:no-effort';

  /// The household's time away that is not over yet; null when the server
  /// has no away mode (an older one), so the app hides it.
  Future<List<MemberAway>?> listAway(String groupId) async {
    ensureValidGroupId(groupId);
    try {
      // include=ended (plan 072, thread 6): the reader's own time away that
      // ended lately and passed turns on, after the rest; an older server
      // sends only what is not over.
      final r = await _dio.get('/chores/away',
          queryParameters: {'group_id': groupId, 'include': 'ended'});
      final data = r.data;
      if (data is! List) return const [];
      return data
          .map((j) => MemberAway.fromJson((j as Map).cast<String, dynamic>()))
          .toList();
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 404 || status == 405) return null;
      throw apiException(e);
    }
  }

  /// Says the signed-in member is away from [start] to [end] (dates, both
  /// included); their turns due then pass to housemates.
  Future<void> setAway(String groupId, DateTime start, DateTime end) async {
    ensureValidGroupId(groupId);
    try {
      await _dio.put('/chores/away', data: {
        'group_id': groupId,
        'starts_on': _date(start),
        'ends_on': _date(end),
      });
    } on DioException catch (e) {
      _logger.e('Set away failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Ends the signed-in member's time away: home from today.
  Future<void> clearAway(String groupId) async {
    ensureValidGroupId(groupId);
    try {
      await _dio.delete('/chores/away', queryParameters: {'group_id': groupId});
    } on DioException catch (e) {
      _logger.e('Clear away failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<List<Chore>> listChores(String groupId,
      {int limit = 50, int offset = 0}) async {
    ensureValidGroupId(groupId);
    try {
      final r = await _dio.get('/chores', queryParameters: {
        'group_id': groupId,
        'limit': limit,
        'offset': offset
      });
      final data = r.data;
      if (data is! List) return [];
      return data.map((j) => Chore.fromJson(j)).toList();
    } on DioException catch (e) {
      _logger.e('List chores failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<List<CurrentChore>> listCurrentChores(
    String groupId, {
    int limit = 100,
    int offset = 0,
    int dueSoonDays = 7,
  }) async {
    ensureValidGroupId(groupId);
    try {
      final r = await _dio.get('/chores/current', queryParameters: {
        'group_id': groupId,
        'limit': limit,
        'offset': offset,
        'due_soon_days': dueSoonDays,
        // Who a turn was passed on from (plan 072, thread 6), and the
        // cleaning plan (plans/076) with its areas among the chores; an older
        // server answers the chores alone.
        'include': 'handoffs,plan,cleaning',
      });
      return readCurrentChores(r.data);
    } on DioException catch (e) {
      _logger.e('List current chores failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// The household's chores as the server answers them, its cleaning plan
  /// beside one of its areas.
  static List<CurrentChore> readCurrentChores(Object? answer) {
    final (chores, plan) = switch (answer) {
      final List<dynamic> chores => (chores, null),
      {'chores': final List<dynamic> chores} => (
          chores,
          answer['cleaning_plan']
        ),
      _ => (const <dynamic>[], null),
    };
    final entries = [
      for (final c in chores.whereType<Map>()) c.cast<String, dynamic>()
    ];
    if (plan is Map) {
      entries.firstWhereOrNull((e) =>
          (e['chore'] as Map)['cleaning_plan_id'] !=
          null)?['cleaning_plan'] = plan;
    }
    return [for (final e in entries) CurrentChore.fromJson(e)];
  }

  /// Makes the cleaning plan [id] of a household, changes it, or starts it
  /// again once it was stopped: [changes] as the server takes them.
  Future<void> saveCleaningPlan(String id, Map<String, dynamic> changes,
          {String? idempotencyKey}) =>
      _cleaning('PUT', id, changes, idempotencyKey);

  /// Stops it: the chores that went into it are back.
  Future<void> stopCleaningPlan(String id, {String? idempotencyKey}) =>
      _cleaning('DELETE', id, null, idempotencyKey);

  /// Has two people change places in one week of the plan, or takes that back.
  Future<void> swapCleaningWeek(String planId, Map<String, dynamic> swap,
          {bool undo = false, String? idempotencyKey}) =>
      _cleaning(undo ? 'DELETE' : 'PUT', '$planId/swaps/${swap['id']}',
          undo ? null : ({...swap}..remove('id')), idempotencyKey);

  Future<void> _cleaning(String method, String path, Map<String, dynamic>? body,
      String? idempotencyKey) async {
    try {
      await _dio.request('/cleaning-plans/$path',
          data: body,
          options: (outboxOptions(idempotencyKey) ?? Options())
            ..method = method);
    } on DioException catch (e) {
      _logger.e('Change cleaning plan failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<Chore> getChore(String id) async {
    try {
      final r = await _dio.get('/chores/$id');
      return Chore.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Get chore failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<ChoreDetails> getChoreDetails(String id, {int dueSoonDays = 7}) async {
    try {
      final r = await _dio.get(
        '/chores/$id/details',
        queryParameters: {'due_soon_days': dueSoonDays},
      );
      return ChoreDetails.fromJson((r.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Get chore details failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<Chore> updateChore(String id, UpdateChoreRequest req) =>
      updateChoreBody(id, req.toJson());

  /// [updateChore] from an already-encoded request, which is how a queued
  /// offline edit is stored and replayed.
  Future<Chore> updateChoreBody(
    String id,
    Map<String, dynamic> body, {
    String? idempotencyKey,
  }) async {
    try {
      try {
        final r = await _dio.patch('/chores/$id',
            data: body, options: outboxOptions(idempotencyKey));
        return Chore.fromJson(r.data);
      } on DioException catch (e) {
        if (!_refusedEffort(e, body)) rethrow;
        final r = await _dio.patch('/chores/$id',
            data: Map.of(body)..remove('effort'),
            options: outboxOptions(_withoutEffortKey(idempotencyKey)));
        return Chore.fromJson(r.data);
      }
    } on DioException catch (e) {
      _logger.e('Update chore failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> deleteChore(String id, {String? idempotencyKey}) async {
    try {
      await _dio.delete('/chores/$id', options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Delete chore failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// [assignmentId] names the turn the person saw: a turn finished
  /// meanwhile answers 409 rather than the next person's being completed.
  /// [completedAt] is when it was done, for a tap sent later: the server
  /// dates it then and counts the next turn from then. Both go as query
  /// parameters, which a server that predates them ignores (an unknown body
  /// field is refused). So does [doneBy], when a housemate did it: an older
  /// server would say it was the reader, so it is only asked for where
  /// [CurrentChore.marks] shows that the server knows.
  Future<void> completeChore(String id,
      {String? notes,
      String? doneBy,
      String? assignmentId,
      DateTime? completedAt,
      String? idempotencyKey}) async {
    try {
      await _dio.post('/chores/$id/complete',
          queryParameters: {
            if (completedAt != null)
              'completed_at': completedAt.toUtc().toIso8601String(),
            if (assignmentId != null) 'assignment_id': assignmentId,
            if (doneBy != null) 'done_by': doneBy,
          },
          data: CompleteChoreRequest(notes: notes).toJson(),
          options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Complete chore failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Answers one of the server's offers about a chore's plan: a yes changes
  /// it, a no is kept and it is not offered again.
  Future<void> answerOffer(String id, ChoreOffer offer,
      {required bool yes, String? idempotencyKey}) async {
    try {
      await _dio.post('/chores/$id/offer',
          data: {
            'kind': offer.kind,
            if (offer.everyDays > 0) 'every_days': offer.everyDays,
            if (offer.weekday.isNotEmpty) 'weekday': offer.weekday,
            'yes': yes,
          },
          options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Answer chore offer failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// [assignmentId] names the turn skipped and [completedAt] when, as for
  /// [completeChore].
  Future<void> skipChore(String id,
      {String? skipReason,
      String? assignmentId,
      DateTime? completedAt,
      String? idempotencyKey}) async {
    try {
      await _dio.post('/chores/$id/skip',
          queryParameters: {
            if (assignmentId != null) 'assignment_id': assignmentId,
            if (completedAt != null)
              'completed_at': completedAt.toUtc().toIso8601String(),
          },
          data: SkipChoreRequest(skipReason: skipReason).toJson(),
          options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Skip chore failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> rescheduleChore(
    String id, {
    DateTime? dueDate,
    String? assigneeId,
    String? idempotencyKey,
  }) async {
    try {
      await _dio.patch(
        '/chores/$id/pending',
        data: RescheduleChoreRequest(
          dueDate: dueDate,
          assigneeId: assigneeId,
        ).toJson(),
        options: outboxOptions(idempotencyKey),
      );
    } on DioException catch (e) {
      _logger.e('Reschedule chore failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// [assignmentId] names the turn taken back (a query parameter, ignored
  /// by a server that predates it): one the chore has moved past answers
  /// 409 instead of taking back a housemate's.
  Future<void> undoLastChoreExecution(String id,
      {String? assignmentId, String? idempotencyKey}) async {
    try {
      await _dio.post('/chores/$id/undo',
          queryParameters: {
            if (assignmentId != null) 'assignment_id': assignmentId,
          },
          options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Undo chore execution failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<List<ChoreSubtask>> listSubtasks(String choreId) async {
    try {
      final r = await _dio.get('/chores/$choreId/subtasks');
      final data = r.data;
      if (data is! List) return [];
      return data
          .map((j) => ChoreSubtask.fromJson((j as Map).cast<String, dynamic>()))
          .toList();
    } on DioException catch (e) {
      _logger.e('List subtasks failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<ChoreSubtask> createSubtask(String choreId, String title,
      {String? idempotencyKey}) async {
    try {
      final r = await _dio.post('/chores/$choreId/subtasks',
          data: CreateSubtaskRequest(title: title).toJson(),
          options: outboxOptions(idempotencyKey));
      return ChoreSubtask.fromJson((r.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Create subtask failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// [assignmentId] names the turn a tick was made for and [tickedAt] when:
  /// query parameters, which a server that predates them ignores. One for a
  /// turn that has ended answers 409, as the next starts with them all to do.
  Future<ChoreSubtask> updateSubtask(
    String subtaskId, {
    String? title,
    bool? completed,
    int? position,
    String? assignmentId,
    DateTime? tickedAt,
    String? idempotencyKey,
  }) async {
    try {
      final r = await _dio.patch('/chores/subtasks/$subtaskId',
          queryParameters: {
            if (assignmentId != null) 'assignment_id': assignmentId,
            if (tickedAt != null)
              'ticked_at': tickedAt.toUtc().toIso8601String(),
          },
          data: UpdateSubtaskRequest(
            title: title,
            completed: completed,
            position: position,
          ).toJson(),
          options: outboxOptions(idempotencyKey));
      return ChoreSubtask.fromJson((r.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Update subtask failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// The subtasks of [choreId] in the order of [subtaskIds].
  Future<void> orderSubtasks(String choreId, List<String> subtaskIds,
      {String? idempotencyKey}) async {
    try {
      await _dio.put('/chores/$choreId/subtasks/reorder',
          data: {'subtask_ids': subtaskIds},
          options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Reorder subtasks failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Thanks for a done turn, said or taken back.
  Future<void> thank(String choreId, String turnId,
      {required bool thanks, String? idempotencyKey}) async {
    final path = '/chores/$choreId/turns/$turnId/thanks';
    final options = outboxOptions(idempotencyKey);
    try {
      await (thanks
          ? _dio.put(path, options: options)
          : _dio.delete(path, options: options));
    } on DioException catch (e) {
      _logger.e('Thank for chore failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> deleteSubtask(String subtaskId, {String? idempotencyKey}) async {
    try {
      await _dio.delete('/chores/subtasks/$subtaskId',
          options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Delete subtask failed: ${e.response?.data}');
      throw apiException(e);
    }
  }
}
