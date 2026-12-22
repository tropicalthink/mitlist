import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';
import 'package:uuid/uuid.dart';
import 'package:web/web.dart' as web;

import 'departed_pages.dart';

/// The app's database in a browser, shared with its other tabs through
/// `web/drift_worker.dart`.
QueryExecutor openWebDatabase(String name) =>
    DatabaseConnection.delayed(Future(() async {
      final pageName = await _holdPageName();
      final result = await WasmDatabase.open(
        databaseName: name,
        // Served from `web/sqlite3.wasm` (copied from pub cache).
        sqlite3Uri: Uri.parse('/sqlite3.wasm'),
        // Compiled from `web/drift_worker.dart`.
        driftWorkerUri: Uri.parse('/drift_worker.dart.js'),
      );
      final connection = result.resolvedExecutor;
      switch (result.chosenImplementation) {
        case WasmStorageImplementation.sharedIndexedDb:
        case WasmStorageImplementation.opfsShared:
          _introduce(connection, pageName);
        case WasmStorageImplementation.opfsLocks:
        case WasmStorageImplementation.unsafeIndexedDb:
        case WasmStorageImplementation.inMemory:
          // Held by this page alone, and gone with it.
          break;
      }
      return connection;
    }));

/// Takes a web lock no other page has and never gives it back. Null where
/// the browser has no locks.
Future<String?> _holdPageName() async {
  final navigator = web.window.navigator as JSObject;
  if (navigator['locks'] == null) return null;
  final name = 'mitlist-page-${const Uuid().v4()}';
  final held = Completer<String?>();
  unawaited(web.window.navigator.locks
      .request(
        name,
        ((JSAny? _) {
          held.complete(name);
          return Completer<JSAny?>().future.toJS;
        }).toJS,
      )
      .toDart
      .then<void>((_) {}, onError: (_) {
    if (!held.isCompleted) held.complete(null);
  }));
  return held.future;
}

/// Tells the worker who this page is before anything else is asked of it.
/// Not awaited: a worker from before this one, kept alive by another tab,
/// treats it as any other statement.
void _introduce(DatabaseConnection connection, String? pageName) {
  void say(String sql, String name) => connection.executor
      .runSelect(sql, [name]).then<void>((_) {}, onError: (_) {});

  if (pageName != null) say(kPageHelloSql, pageName);

  // A page left for another site may be kept, frozen, for the way back: it
  // exists, so its lock is still held, but it will not end a transaction
  // either. So a page says goodbye as it is put away, and one that is shown
  // again starts over, as the worker no longer listens to it. This is also
  // all there is without locks.
  web.window.addEventListener(
      'pagehide', ((web.Event _) => say(kPageGoodbyeSql, '')).toJS);
  web.window.addEventListener(
      'pageshow',
      ((web.PageTransitionEvent event) {
        if (event.persisted) web.window.location.reload();
      }).toJS);
}
