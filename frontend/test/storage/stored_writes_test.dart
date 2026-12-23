// The channel drift's own web support is built on.
// ignore_for_file: experimental_member_use
import 'dart:async';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/storage/web/stored_writes.dart';

class _TestDb extends GeneratedDatabase {
  _TestDb(super.executor);

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
      onCreate: (_) => customStatement('CREATE TABLE t (v TEXT)'));

  Future<void> add(String value) =>
      customInsert('INSERT INTO t VALUES (?)', variables: [Variable(value)]);

  Future<int> count() async =>
      (await customSelect('SELECT COUNT(*) AS n FROM t').getSingle())
          .read<int>('n');
}

/// A browser's storage that takes as long as the test says.
class _Storage {
  final asked = <Completer<void>>[];

  Future<void> call() {
    final stored = Completer<void>();
    asked.add(stored);
    return stored.future;
  }
}

void main() {
  late _Storage storage;
  late _TestDb db;

  setUp(() {
    storage = _Storage();
    db = _TestDb(NativeDatabase.memory()
        .interceptWith(StoredWrites(storage.call, patience: _patience)));
  });
  tearDown(() => db.close());

  test('a write is answered once it is stored, and reads do not wait',
      () async {
    // Opening it, which creates the table, waits for nothing.
    expect(await db.count(), 0);
    expect(storage.asked, isEmpty);

    var answered = false;
    final write = db.add('milk').then((_) => answered = true);
    while (storage.asked.isEmpty) {
      await pumpEventQueue(times: 1);
    }
    await pumpEventQueue();
    expect(answered, isFalse);
    expect(await db.count(), 1);

    storage.asked.single.complete();
    await write;
  });

  test('a transaction waits once, at its commit', () async {
    var answered = false;
    final write = db.transaction(() async {
      await db.add('milk');
      await db.add('bread');
      expect(storage.asked, isEmpty);
    }).then((_) => answered = true);
    while (storage.asked.isEmpty) {
      await pumpEventQueue(times: 1);
    }
    await pumpEventQueue();
    expect(answered, isFalse);
    storage.asked.single.complete();
    await write;
    expect(await db.count(), 2);
  });

  test('storage that hangs does not hang the app', () async {
    await db.add('milk');
    expect(storage.asked.single.isCompleted, isFalse);
    // Only the first write waited.
    await db.add('bread').timeout(_patience ~/ 2);
    expect(await db.count(), 2);

    // Caught up: writes wait again.
    storage.asked.single.complete();
    await pumpEventQueue();
    final write = db.add('soap');
    while (storage.asked.length < 2) {
      await pumpEventQueue(times: 1);
    }
    storage.asked.last.complete();
    await write;
  });
}

const _patience = Duration(milliseconds: 200);
