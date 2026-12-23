import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/storage/app_database.dart';

/// What the app remembers about a synced id must agree with its queue: when
/// the bookkeeping of a create fails, the queue still names the temporary id.
void main() {
  late AppDatabase db;
  final known = <String, String>{};

  setUp(() {
    known.clear();
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
  });
  tearDown(() => db.close());

  test('a synced id is forgotten when its transaction fails', () async {
    await expectLater(db.transaction(() async {
      db.noteSyncedId('local-1', 'server-1', also: known);
      expect(known, {'local-1': 'server-1'});
      throw StateError('the disk is full');
    }), throwsStateError);
    expect(known, isEmpty);
    expect(db.syncedIds, isEmpty);

    await expectLater(db.transaction(() async {
      await db.transaction(
          () async => db.noteSyncedId('local-1', 'server-1', also: known));
      throw StateError('the disk is full');
    }), throwsStateError, reason: 'noted in a transaction within it');
    expect(known, isEmpty);
    expect(db.syncedIds, isEmpty);
  });

  test('and kept when it succeeds', () async {
    await db.transaction(() => db.transaction(
        () async => db.noteSyncedId('local-1', 'server-1', also: known)));
    expect(known, {'local-1': 'server-1'});
    expect(db.syncedIds, {'local-1': 'server-1'});
  });
}
