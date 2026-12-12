import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as s3;

// Upgrading to v22 keeps what the outbox knew about each op's key: one the
// server may hold stays sent, one it refused gets a fresh key (the old one
// only answers with that refusal, or a 409 once the body changed).

void main() {
  test('v21 to v22 keeps sent ops sent and re-keys refused ones', () async {
    final dir = Directory.systemTemp.createTempSync('mitv21');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/mitlist_v21.sqlite';
    final raw = s3.sqlite3.open(path);
    raw.execute('''
      CREATE TABLE "outbox_ops" (
        "id" TEXT NOT NULL, "type" TEXT NOT NULL, "payload_json" TEXT NOT NULL,
        "idempotency_key" TEXT NULL, "created_at" INTEGER NOT NULL,
        "last_attempt_at" INTEGER NULL,
        "attempt_count" INTEGER NOT NULL DEFAULT 0, "last_error" TEXT NULL,
        "entity_type" TEXT NULL, "entity_id" TEXT NULL,
        PRIMARY KEY ("id"));
      INSERT INTO outbox_ops VALUES
        ('refused', 'createMealPlan', '{}', 'createMealPlan:a', 0, 5, 10,
         'http:404', NULL, NULL),
        ('unanswered', 'createList', '{}', 'createList:b', 0, 5, 0,
         'timeout', NULL, NULL),
        ('retried', 'createList', '{}', 'createList:c', 0, NULL, 0, NULL,
         NULL, NULL),
        ('session', 'createList', '{}', 'createList:d', 0, 5, 0,
         'http:401', NULL, NULL),
        ('slow', 'createList', '{}', 'createList:e', 0, 5, 0,
         'http:408', NULL, NULL),
        ('limited', 'createList', '{}', 'createList:f', 0, 5, 0,
         'http:429', NULL, NULL);
      PRAGMA user_version = 21;
    ''');
    raw.dispose();

    final db = AppDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);
    final ops = {
      for (final op in await db.select(db.outboxOps).get()) op.id: op
    };

    expect(ops['refused']!.sent, isFalse);
    expect(ops['refused']!.idempotencyKey, isNot('createMealPlan:a'));
    expect(ops['refused']!.idempotencyKey, startsWith('createMealPlan:a'));
    expect(ops['unanswered']!.sent, isTrue);
    expect(ops['unanswered']!.idempotencyKey, 'createList:b');
    expect(ops['retried']!.sent, isFalse);
    // No verdict on the op (the session, a slow read, rate limiting): the
    // app counts these as sent, not refused, and so does the upgrade.
    for (final (id, key) in [
      ('session', 'createList:d'),
      ('slow', 'createList:e'),
      ('limited', 'createList:f'),
    ]) {
      expect(ops[id]!.sent, isTrue, reason: id);
      expect(ops[id]!.idempotencyKey, key, reason: id);
    }
  });
}
