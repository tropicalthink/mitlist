// ignore_for_file: prefer_single_quotes
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as s3;

/// v23's list_items_table. v24 adds what a line is for (plans/072 threads):
/// for_meal_plan_id and for_chore_id, and a partial index on each.
const _v23Schema = '''
CREATE TABLE "list_items_table" (
  "id" TEXT NOT NULL, "list_id" TEXT NOT NULL, "name" TEXT NOT NULL,
  "quantity" REAL NOT NULL, "unit" TEXT NOT NULL,
  "checked" INTEGER NOT NULL CHECK ("checked" IN (0, 1)),
  "position" INTEGER NOT NULL, "price_cents" INTEGER, "canonical_item_id" TEXT,
  "added_by" TEXT, "note" TEXT NOT NULL DEFAULT '',
  "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL,
  PRIMARY KEY ("id"));
''';

void main() {
  test('v23→v24 adds the line links and their indexes, keeping rows', () async {
    final dir = Directory.systemTemp.createTempSync('mitv23');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/mitlist_v23.sqlite';
    final raw = s3.sqlite3.open(path);
    raw.execute(_v23Schema);
    raw.execute(
        "INSERT INTO list_items_table (id,list_id,name,quantity,unit,checked,position,created_at,updated_at) VALUES "
        "('i1','l1','Basil',1.0,'',0,0,0,0)");
    raw.execute('PRAGMA user_version = 23;');
    raw.dispose();

    final db = AppDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);

    final rows = await db.getItemsByListOnce('l1');
    expect(rows.single.name, 'Basil');
    expect(rows.single.forMealPlanId, isNull);
    expect(rows.single.forChoreId, isNull);

    final indexes = await db
        .customSelect(
            "SELECT name FROM sqlite_master WHERE type='index' AND name LIKE 'idx_list_items_table_for_%'")
        .get();
    expect(indexes.map((r) => r.read<String>('name')).toSet(),
        {'idx_list_items_table_for_meal', 'idx_list_items_table_for_chore'});

    await (db.update(db.listItemsTable)..where((t) => t.id.equals('i1')))
        .write(const ListItemsTableCompanion(forMealPlanId: Value('m1')));
    expect((await db.getItemsByListOnce('l1')).single.forMealPlanId, 'm1');
  });
}
