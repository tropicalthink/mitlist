import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:drift/remote.dart';
// drift's worker cannot be told to serve through [DepartedPages].
// ignore_for_file: implementation_imports, experimental_member_use
import 'package:drift/src/web/channel_new.dart';
import 'package:drift/src/web/wasm_setup/protocol.dart';
import 'package:drift/src/web/wasm_setup/shared.dart';
import 'package:drift/drift.dart'
    show ApplyInterceptor, LazyDatabase, QueryExecutor;
import 'package:drift/wasm.dart';
import 'package:sqlite3/wasm.dart';
import 'package:web/web.dart' as web;

import 'departed_pages.dart';
import 'stored_writes.dart';

/// The worker holding the app's database in a browser: drift's own, except
/// that a database several pages share is served through [DepartedPages], and
/// one kept in IndexedDB answers through [StoredWrites].
void databaseWorkerMain() {
  final scope = globalContext;
  final databases = _SharedDatabases();
  // Registered before drift's own listeners, so these see each message first
  // and keep the ones they handle.
  if (scope.instanceOfString('SharedWorkerGlobalScope')) {
    web.EventStreamProviders.connectEvent
        .forTarget(scope as web.EventTarget)
        .listen((event) {
      final port = (event as web.MessageEvent).ports.toDart.first;
      web.EventStreamProviders.messageEvent.forTarget(port).listen((event) =>
          databases.take(event, WasmStorageImplementation.sharedIndexedDb));
    });
  } else {
    web.EventStreamProviders.messageEvent
        .forTarget(scope as web.EventTarget)
        .listen((event) =>
            databases.take(event, WasmStorageImplementation.opfsShared));
  }
  WasmDatabase.workerMainForOpen();
}

class _SharedDatabases {
  final _open = <String, ({DriftServer server, DepartedPages pages})>{};
  final _opener = DriftServerController(null);

  /// Serves [event]'s page when it asks for a database in [storage].
  void take(web.MessageEvent event, WasmStorageImplementation storage) {
    final message = WasmInitializationMessage.read(event);
    if (message is! ServeDriftDatabase ||
        message.storage != storage ||
        !message.newSerialization) {
      return;
    }
    event.stopImmediatePropagation();
    // Kept until the browser ends the worker, with the last page.
    final database = _open.putIfAbsent(
      message.databaseName,
      () => (
        server: DriftServer(LazyDatabase(
            () => storage == WasmStorageImplementation.sharedIndexedDb
                ? _openInIndexedDb(message)
                : _opener.openConnection(
                    sqlite3WasmUri: message.sqlite3WasmUri,
                    databaseName: message.databaseName,
                    storage: message.storage,
                    initializer: null,
                    enableMigrations: message.enableMigrations,
                  ))),
        pages: DepartedPages(whenGone: _whenGone),
      ),
    );
    database.server.serve(
      database.pages.watch(message.port.channel(
        explicitClose: message.protocolVersion >= ProtocolVersion.v1,
        webNativeSerialization: true,
        nativeSerializionVersion: message.protocolVersion.versionCode,
      )),
      serialize: false,
    );
  }
}

/// What drift's own opener does for this storage, which keeps the file system
/// to itself.
Future<QueryExecutor> _openInIndexedDb(ServeDriftDatabase message) async {
  final sqlite3 = await WasmSqlite3.loadFromUrl(message.sqlite3WasmUri);
  final files = await IndexedDbFileSystem.open(dbName: message.databaseName);
  sqlite3.registerVirtualFileSystem(files, makeDefault: true);
  return WasmDatabase(
    sqlite3: sqlite3,
    path: '/database',
    enableMigrations: message.enableMigrations,
  ).interceptWith(StoredWrites(files.flush));
}

/// A page holds a web lock of its own name for as long as it exists; the
/// browser gives it to the next in line, here, the moment the page is gone.
Future<void> _whenGone(String pageName) {
  final navigator = globalContext['navigator'] as JSObject?;
  final locks = navigator?['locks'] as web.LockManager?;
  // No locks here: the page says goodbye itself.
  if (locks == null) return Completer<void>().future;
  final gone = Completer<void>();
  locks.request(
    pageName,
    ((JSAny? _) {
      if (!gone.isCompleted) gone.complete();
      return null;
    }).toJS,
  );
  return gone.future;
}
