// The channel drift's own web support is built on.
// ignore_for_file: experimental_member_use
import 'dart:async';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:drift/remote.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/storage/web/departed_pages.dart';
import 'package:stream_channel/stream_channel.dart';

/// Pages of one browser on one database: the server drift runs in the shared
/// worker, each page over its own channel.
class _Browser {
  final _gone = <String, Completer<void>>{};
  final _server = DriftServer(NativeDatabase.memory());
  late final _pages = DepartedPages(whenGone: (name) => _gone[name]!.future);

  Future<_TestDb> open(String name,
      {Future<void> Function(Migrator)? onCreate}) async {
    _gone[name] = Completer<void>();
    final link = StreamChannelController<Object?>();
    unawaited(_server.serve(_pages.watch(link.local), serialize: false));
    final connection =
        await connectToRemoteAndInitialize(link.foreign, serialize: false);
    unawaited(connection.executor.runSelect(kPageHelloSql, [name]));
    return _TestDb(connection, onCreate);
  }

  void close(String name) => _gone[name]!.complete();
}

class _TestDb extends GeneratedDatabase {
  _TestDb(super.connection, this._onCreate);

  final Future<void> Function(Migrator)? _onCreate;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: _onCreate ??
            (_) => customStatement('CREATE TABLE IF NOT EXISTS t (v TEXT)'),
      );

  Future<List<String>> values() async => [
        for (final row in await customSelect('SELECT v FROM t').get())
          row.read<String>('v'),
      ];
}

void main() {
  const soon = Duration(seconds: 2);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('a page reloaded in the middle of a transaction frees the database',
      () async {
    final browser = _Browser();
    final before = await browser.open('before');
    await before.customStatement("INSERT INTO t VALUES ('kept')");
    final inside = Completer<void>();
    unawaited(before.transaction(() async {
      await before.customStatement("INSERT INTO t VALUES ('half done')");
      // A nested one too: both have to end, the inner first.
      await before.transaction(() async {
        await before.customStatement("INSERT INTO t VALUES ('deeper')");
        inside.complete();
        await Completer<void>().future;
      });
    }));
    await inside.future;

    final after = await browser.open('after');
    final read = after.values();
    browser.close('before');

    expect(await read.timeout(soon), ['kept']);
    await after.transaction(
        () => after.customStatement("INSERT INTO t VALUES ('new')"));
    expect(await after.values().timeout(soon), ['kept', 'new']);
  });

  test('a transaction still waiting for its turn never starts for a gone page',
      () async {
    final browser = _Browser();
    final open = await browser.open('open');
    final waiting = await browser.open('waiting');
    await open.values();
    await waiting.values();
    final release = Completer<void>();
    final running = open.transaction(() async {
      await open.customStatement("INSERT INTO t VALUES ('mine')");
      await release.future;
    });
    unawaited(waiting.transaction(
        () => waiting.customStatement("INSERT INTO t VALUES ('gone')")));
    await pumpEventQueue();
    browser.close('waiting');
    await pumpEventQueue();
    release.complete();
    await running;

    expect(await open.values().timeout(soon), ['mine']);
  });

  test('the next page finishes a schema the first one left half made',
      () async {
    final browser = _Browser();
    final started = Completer<void>();
    final first = await browser.open('first', onCreate: (_) async {
      started.complete();
      await Completer<void>().future;
    });
    unawaited(first.values());
    await started.future;
    browser.close('first');
    await pumpEventQueue();

    final second = await browser.open('second');
    expect(await second.values().timeout(soon), isEmpty);
  });
}
