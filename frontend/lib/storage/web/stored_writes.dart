import 'dart:async';

import 'package:drift/drift.dart';

/// Answers a write only once the browser has stored it.
///
/// Where the database lives in IndexedDB (Safari always, and any browser on a
/// plain http address), sqlite works on a copy in the worker's memory and the
/// browser stores the changes a moment later. The worker ends with the last
/// page, so a line added just before a reload or a closed tab was on the
/// screen, not in the browser's storage, and gone.
///
/// Reads are not held back, statements inside a transaction wait for its
/// commit, and creating or upgrading the schema (which drift runs on the
/// executor underneath) does not wait at all.
class StoredWrites extends QueryInterceptor {
  StoredWrites(this._store,
      {this.patience = const Duration(milliseconds: 500)});

  /// Completes once everything written so far is stored.
  final Future<void> Function() _store;

  /// A browser whose storage hangs must not hang the app with it: after this
  /// long the write is answered from memory, and so is every other until the
  /// storage has caught up.
  final Duration patience;
  bool _behind = false;

  Future<T> _stored<T>(QueryExecutor executor, Future<T> write) async {
    final result = await write;
    if (executor is! TransactionExecutor) await _wait();
    return result;
  }

  Future<void> _wait() async {
    if (_behind) return;
    final stored = _store();
    await stored.timeout(patience, onTimeout: () {
      _behind = true;
      stored.whenComplete(() => _behind = false).ignore();
    });
  }

  @override
  Future<void> commitTransaction(TransactionExecutor inner) async {
    await inner.send();
    await _wait();
  }

  @override
  Future<void> runBatched(
          QueryExecutor executor, BatchedStatements statements) =>
      _stored(executor, executor.runBatched(statements));

  @override
  Future<void> runCustom(
          QueryExecutor executor, String statement, List<Object?> args) =>
      _stored(executor, executor.runCustom(statement, args));

  @override
  Future<int> runInsert(
          QueryExecutor executor, String statement, List<Object?> args) =>
      _stored(executor, executor.runInsert(statement, args));

  @override
  Future<int> runDelete(
          QueryExecutor executor, String statement, List<Object?> args) =>
      _stored(executor, executor.runDelete(statement, args));

  @override
  Future<int> runUpdate(
          QueryExecutor executor, String statement, List<Object?> args) =>
      _stored(executor, executor.runUpdate(statement, args));
}
