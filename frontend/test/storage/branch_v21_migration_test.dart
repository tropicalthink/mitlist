import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as s3;

// Before main's recipe total time came in (v21), this branch shipped the
// outbox's sent column as v21 and main's step became v22. A phone that ran
// the branch build is at v21 with sent and without total_time: opening it at
// v22 must add total_time and leave sent, and what the branch's step already
// did to the ops, alone.

void main() {
  test('a pre-merge v21 database (outbox sent, no total time) opens at v22',
      () async {
    final dir = Directory.systemTemp.createTempSync('mitbranchv21');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/mitlist_branch_v21.sqlite';
    final raw = s3.sqlite3.open(path);
    raw.execute('''
      CREATE TABLE "outbox_ops" (
        "id" TEXT NOT NULL, "type" TEXT NOT NULL, "payload_json" TEXT NOT NULL,
        "idempotency_key" TEXT NULL, "created_at" INTEGER NOT NULL,
        "last_attempt_at" INTEGER NULL,
        "attempt_count" INTEGER NOT NULL DEFAULT 0, "last_error" TEXT NULL,
        "entity_type" TEXT NULL, "entity_id" TEXT NULL,
        "sent" INTEGER NOT NULL DEFAULT 0 CHECK ("sent" IN (0, 1)),
        PRIMARY KEY ("id"));
      INSERT INTO outbox_ops VALUES
        ('refused', 'createMealPlan', '{}', 'createMealPlan:a:0f0f', 0, 5, 10,
         'http:404', NULL, NULL, 0),
        ('unanswered', 'createList', '{}', 'createList:b', 0, 5, 0,
         'timeout', NULL, NULL, 1),
        ('queued', 'createList', '{}', 'createList:c', 0, NULL, 0, NULL,
         NULL, NULL, 0);
      CREATE TABLE recipes_table (
        id TEXT NOT NULL PRIMARY KEY, title TEXT NOT NULL,
        description TEXT NOT NULL, prep_time INTEGER NOT NULL,
        cook_time INTEGER NOT NULL, servings INTEGER NOT NULL, image_url TEXT,
        visibility TEXT NOT NULL DEFAULT 'private', group_id TEXT,
        tags_json TEXT NOT NULL DEFAULT '[]', created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL);
      INSERT INTO recipes_table
        (id, title, description, prep_time, cook_time, servings, created_at,
         updated_at)
      VALUES ('r1', 'Soup', '', 10, 30, 4, 0, 0);
      PRAGMA user_version = 21;
    ''');
    raw.dispose();

    final db = AppDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);

    final recipe = await (db.select(db.recipesTable)
          ..where((t) => t.id.equals('r1')))
        .getSingle();
    expect(recipe.title, 'Soup');
    expect(recipe.totalTime, 0);

    final ops = {
      for (final op in await db.select(db.outboxOps).get()) op.id: op
    };
    // The branch's step already re-keyed the refused op and marked the
    // others: nothing is done twice.
    expect(ops['refused']!.sent, isFalse);
    expect(ops['refused']!.idempotencyKey, 'createMealPlan:a:0f0f');
    expect(ops['unanswered']!.sent, isTrue);
    expect(ops['queued']!.sent, isFalse);
  });
}
