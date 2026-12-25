import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:uuid/uuid.dart';

import '../services/api_error_mapper.dart';
import '../storage/app_database.dart';
import 'outbox_error_classifier.dart';
import 'server_answers.dart';

typedef OutboxOpHandler = Future<void> Function(
    OutboxOp op, Map<String, dynamic> payload);

/// Why an op failed, as its `last_error` stores it: a code, never words, so
/// the sync sheets say it in the reader's language when they draw it
/// (`outboxErrorText`).
abstract final class OutboxErrorCode {
  /// No answer from our server: offline, no route, a page not from it.
  static const unreachable = 'unreachable';

  /// The request ran out of time.
  static const timeout = 'timeout';

  /// Failed on the device, before or after the server.
  static const failed = 'failed';

  /// Our server answered with [status], for example `http:403`.
  static String http(int status) => 'http:$status';

  /// The status in [code] when it is an [http] code.
  static int? statusOf(String code) =>
      code.startsWith('http:') ? int.tryParse(code.substring(5)) : null;

  static String of(Object error) {
    final cause = error is ApiException ? error.cause : error;
    if (cause is! DioException) {
      // A failure the app named itself, before any request
      // (MealPlanRepository.entriesUnsupportedError): its own code.
      if (error is ApiException && error.code != null) return error.code!;
      return failed;
    }
    switch (cause.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return timeout;
      case DioExceptionType.badResponse:
      case DioExceptionType.unknown:
        final status = cause.response?.statusCode;
        return status == null ? unreachable : http(status);
      case DioExceptionType.connectionError:
      case DioExceptionType.cancel:
      case DioExceptionType.badCertificate:
        return unreachable;
    }
  }
}

/// Whether the server may hold what [op] wrote: it went out and no answer
/// said it was refused (no answer, a timeout, a 5xx, a 409 for its key, or a
/// failure on the device after it left). A refusal (any other 4xx) and an
/// op never sent leave nothing on the server. A Retry does not change it.
bool outboxOpMayHaveLanded(OutboxOp op) => op.sent;

/// Whether a newer change may be folded into [op] (merged into it, or it
/// into the change that replaces it): never sent, so no key on the server
/// holds its body, and not failed for good, so no refusal comes with it.
bool outboxOpTakesFold(OutboxOp op) => !op.sent && !outboxOpFailedForGood(op);

/// Whether [op] failed for good: it waits in the sync sheet for Retry or
/// Discard and is not on its way to the server, so no overlay of pending
/// changes lays it over what the server holds.
bool outboxOpFailedForGood(OutboxOp op) =>
    op.attemptCount >= kOutboxMaxAttempts;

/// Whether [op], a change to something, lays over the server's copy of it on
/// screen: while it is on its way. Failed for good (refused, say), it waits
/// in the sync sheet for Retry or Discard, and the screen shows what the
/// server holds. A change to something made on this device ([madeHere])
/// always shows: no server copy stands in for it, and it fails for good only
/// waiting with that thing's create.
bool outboxChangeShows(OutboxOp op, {bool madeHere = false}) =>
    madeHere || !outboxOpFailedForGood(op);

/// A newer edit of a thing sets the fields of [patch]: the older edits of it
/// in [older] that failed for good without reaching the server (refused, or
/// parked) lose those fields, and go when none is left. Retried, they would
/// send the replaced values over the newer ones. Each op's payload holds its
/// fields under `patch`.
Future<void> dropReplacedFields(
  AppDatabase db,
  Iterable<OutboxOp> older,
  Map<String, dynamic> patch,
) async {
  for (final op in older) {
    if (op.sent || !outboxOpFailedForGood(op)) continue;
    final payload = jsonDecode(op.payloadJson);
    if (payload is! Map || payload['patch'] is! Map) continue;
    final left = Map<String, dynamic>.of(
        (payload['patch'] as Map).cast<String, dynamic>())
      ..removeWhere((field, _) => patch.containsKey(field));
    if (left.isEmpty) {
      await db.deleteOutboxOp(op.id);
      continue;
    }
    await (db.update(db.outboxOps)..where((t) => t.id.equals(op.id))).write(
        OutboxOpsCompanion(
            payloadJson: Value(jsonEncode({...payload, 'patch': left}))));
  }
}

/// Keeps [op] queued without sending it, as unsent as it was before the
/// drainer handed it over. Every handler that holds an op back calls it.
Future<void> holdOutboxOp(AppDatabase db, OutboxOp op) async {
  if (!op.sent) await db.setOutboxSent([op.id], sent: false);
}

/// Whether [code] is the server refusing an op: nothing it wrote landed.
bool _isRefusal(String code) {
  final status = OutboxErrorCode.statusOf(code);
  return status != null && isOutboxRefusalStatus(status);
}

/// Clears [create] out of the way of a delete of what it makes. Returns true
/// when the create was dropped: the server cannot have it, so dropping it is
/// the whole delete. Otherwise the create stays queued (re-armed if it had
/// failed for good, so it goes out first) and the caller queues the delete
/// under the temp id, which the create's sync points at the server id.
Future<bool> dropCreateIfUnsent(AppDatabase db, OutboxOp create) async {
  // As it is now: a drain may have sent it since the caller read it.
  final now = await db.getOutboxOpById(create.id);
  if (now == null) return true;
  create = now;
  if (!outboxOpMayHaveLanded(create)) {
    await db.deleteOutboxOp(create.id);
    return true;
  }
  if (create.attemptCount >= kOutboxMaxAttempts) {
    await db.resetFailedOutboxOps(id: create.id);
  }
  return false;
}

/// Whether [op] must wait for a queued [createType] op of [entityId]: true
/// while one is queued. [op] stays queued without spending an attempt, and
/// as unsent as it was; when that create has failed for good, [op] is parked
/// with it, so "Retry" sends both in order. A Retry of the create alone
/// re-arms [op] once the create lands ([AppDatabase.rewriteOutboxPayloadIds]).
Future<bool> waitsForQueuedCreate(
  AppDatabase db,
  OutboxOp op, {
  required String createType,
  required String entityId,
}) async {
  final creates = (await db.getOutboxOpsByType(createType))
      .where((c) => c.entityId == entityId)
      .toList();
  if (creates.isEmpty) return false;
  await holdOutboxOp(db, op);
  if (creates.every((c) => c.attemptCount >= kOutboxMaxAttempts)) {
    await db.markOutboxPermanentFailure(
      op.id,
      error: creates.first.lastError,
      threshold: kOutboxMaxAttempts,
    );
  }
  return true;
}

/// Ops a drain sends together in one request instead of one call each (see
/// [OutboxDrainer.drain]). [T] is the request [take] makes of an op.
class OutboxBatch<T> {
  const OutboxBatch({required this.take, required this.send, this.maxOps = 50});

  /// What [op] goes out as in the request being gathered, [gathered] being
  /// what that request holds so far; null when it cannot go in it (its
  /// handler runs it, after that request).
  final T? Function(OutboxOp op, Map<String, dynamic> payload, List<T> gathered)
      take;

  /// Sends [requests] in one request and keeps what the server accepted
  /// (those ops are gone from the outbox afterwards). Returns, in order, null
  /// for each request that went through and the error of each that failed;
  /// requests past its end did not run. Throws when the request as a whole
  /// failed.
  final Future<List<Object?>> Function(List<T> requests) send;

  /// The most ops one request carries.
  final int maxOps;
}

class OutboxDrainer {
  final AppDatabase _db;
  const OutboxDrainer(this._db);

  /// Runs one batch of up to [limit] ops of [types] (only those [where]
  /// accepts, when given). Returns true when the batch was full and ran to
  /// its end, i.e. more ops may be waiting behind it; false when the queue
  /// ran dry or the pass stopped on a failure.
  ///
  /// With [batch], the ops it takes go out together in one request, in queue
  /// order; an op it leaves to its handler first sends what was gathered
  /// before it.
  ///
  /// [onSecondAnswer] hears of each op a handler finished that had gone out
  /// before: the answer may be the one the server gave the first time, so
  /// what it is about must be read again ([ServerAnswers.readAgain]).
  Future<bool> drain<T>({
    required List<String> types,
    required Map<String, OutboxOpHandler> handlers,
    int limit = 25,
    Duration minBackoff = const Duration(seconds: 5),
    bool Function(OutboxOp op)? where,
    OutboxBatch<T>? batch,
    Future<void> Function(OutboxOp op)? onSecondAnswer,
  }) async {
    var queue = await _db.getOutboxBatchByTypes(types,
        limit: where == null ? limit : 1000, minBackoff: minBackoff);
    final full = where == null && queue.length >= limit;
    if (where != null) queue = queue.where(where).toList();
    if (queue.isEmpty) return false;

    final gathered = <T>[];
    final gatheredOps = <OutboxOp>[];
    Future<bool> send() async {
      if (gatheredOps.isEmpty) return true;
      final gatheredAs = {
        for (final op in gatheredOps) op.id: op.payloadJson,
      };
      var requests = List.of(gathered);
      gatheredOps.clear();
      gathered.clear();
      // Sent from here on: the request may land even if no answer comes.
      var ops = await _db.claimOutboxOps(gatheredAs.keys.toList());
      // Some of them cannot go in one request any more. What is queued behind
      // may build on them (a tick on the add of its line), so it waits, too.
      var leftBehind = false;
      if (ops.length != gatheredAs.length ||
          ops.any((op) => op.payloadJson != gatheredAs[op.id])) {
        // Changed or taken back while the request was being gathered: only
        // what is queued now goes out, as it is now.
        final claimed = ops;
        ops = [];
        requests = [];
        for (final op in claimed) {
          final request = batch!.take(
              op,
              (jsonDecode(op.payloadJson) as Map).cast<String, dynamic>(),
              requests);
          if (request == null) break;
          ops.add(op);
          requests.add(request);
        }
        await _db.setOutboxSent([
          for (final op in claimed.skip(ops.length))
            if (!op.sent) op.id
        ], sent: false);
        if (ops.isEmpty) return claimed.isEmpty;
        leftBehind = ops.length < claimed.length;
      }
      final unsent = [
        for (final op in ops)
          if (!op.sent) op.id
      ];
      final List<Object?> errors;
      try {
        errors = await batch!.send(requests);
      } catch (e) {
        // The first op stands for the request. Refused, none of it landed.
        if (_isRefusal(OutboxErrorCode.of(e))) {
          await _db.setOutboxSent(unsent, sent: false);
        }
        await _settle(ops.first, e);
        return false;
      }
      // The server stops at an op to retry: the ops after it did not run.
      await _db.setOutboxSent([
        for (final op in ops.skip(errors.length))
          if (!op.sent) op.id
      ], sent: false);
      for (var i = 0; i < errors.length; i++) {
        final error = errors[i];
        if (error != null && !await _settle(ops[i], error)) return false;
      }
      return errors.length == ops.length && !leftBehind;
    }

    for (final queued in queue) {
      var read = await _read(queued.id);
      if (read == null) continue;
      final handler = handlers[read.op.type];
      if (handler == null) {
        await _db.deleteOutboxOp(queued.id);
        continue;
      }
      if (batch != null) {
        var request = gatheredOps.length < batch.maxOps
            ? batch.take(read.op, read.payload, gathered)
            : null;
        if (request == null && gatheredOps.isNotEmpty) {
          if (!await send()) return false;
          // What went out may have rewritten this op (an item created in
          // that request has the server's id now).
          read = await _read(queued.id);
          if (read == null) continue;
          request = batch.take(read.op, read.payload, gathered);
        }
        if (request != null) {
          gathered.add(request);
          gatheredOps.add(read.op);
          continue;
        }
      }
      // Sent from here on: the request may land even if no answer comes. A
      // handler that holds the op back says so ([holdOutboxOp]). Read again
      // in the same step: one taken back meanwhile must not go out.
      final op = (await _db.claimOutboxOps([read.op.id])).firstOrNull;
      if (op == null) continue;
      try {
        await handler(
            op, (jsonDecode(op.payloadJson) as Map).cast<String, dynamic>());
      } catch (e) {
        if (!await _settle(op, e)) return false;
        continue;
      }
      if (onSecondAnswer != null &&
          op.sent &&
          await _db.getOutboxOpById(op.id) == null) {
        await onSecondAnswer(op);
      }
    }
    if (!await send()) return false;
    return full;
  }

  /// The queued op [id] with its payload, or null when it is gone (an op
  /// whose payload no longer decodes is dropped).
  Future<({OutboxOp op, Map<String, dynamic> payload})?> _read(
      String id) async {
    final fresh = await _db.getOutboxOpById(id);
    if (fresh == null) return null;
    try {
      return (
        op: fresh,
        payload: (jsonDecode(fresh.payloadJson) as Map).cast<String, dynamic>()
      );
    } catch (_) {
      await _db.deleteOutboxOp(id);
      return null;
    }
  }

  /// Records what [error] means for [op]. Returns false when the pass must
  /// stop (the op is to be retried, and nothing queued behind it may
  /// overtake it).
  Future<bool> _settle(OutboxOp op, Object error) async {
    final cause = error is ApiException ? error.cause ?? error : error;
    final code = OutboxErrorCode.of(error);
    switch (classifyOutboxError(error)) {
      case OutboxErrorDisposition.transient:
        await _db.markOutboxAttempt(op.id, error: code);
        return false;
      case OutboxErrorDisposition.unreachable:
        // Stamp the backoff but spend no attempt: the server never saw
        // this op, so it has earned no evidence of being bad. Stop the
        // pass either way — if one op can't reach the server, neither can
        // the rest, and per-entity ordering must hold.
        await _db.markOutboxAttempt(
          op.id,
          error: code,
          countsTowardFailure: false,
        );
        return false;
      case OutboxErrorDisposition.permanent:
        if (_isRefusal(code)) {
          await _db.markOutboxRefused(op.id,
              error: code,
              idempotencyKey: op.idempotencyKey == null
                  ? null
                  : '${op.type}:${const Uuid().v4()}',
              threshold: kOutboxMaxAttempts);
        } else {
          await _db.markOutboxPermanentFailure(op.id,
              error: code, threshold: kOutboxMaxAttempts, sent: true);
        }
        return true;
      case OutboxErrorDisposition.conflict:
        // The server rejected the write because the row changed under us
        // (409-with-current-state). Record a conflict for the user to
        // resolve, drop the op so it stops retrying, and keep draining.
        await _recordConflict(op, cause);
        await _db.deleteOutboxOp(op.id);
        return true;
    }
  }

  /// Persists a conflict from a failed op so the resolution UI can offer
  /// "keep mine" / "use theirs". [entityType] holds the op type (so keep-mine
  /// re-enqueues a valid op) and the server's current state comes from the
  /// 409 response body's `current` field.
  Future<void> _recordConflict(OutboxOp op, Object error) async {
    String serverJson = '{}';
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map && data['current'] != null) {
        serverJson = jsonEncode(data['current']);
      }
    }
    await _db.insertConflict(
      ConflictsCompanion.insert(
        id: op.id,
        entityType: op.type,
        entityId: op.entityId ?? op.id,
        localPayloadJson: op.payloadJson,
        serverPayloadJson: serverJson,
        createdAt: DateTime.now(),
      ),
    );
  }
}
