// ignore_for_file: prefer_single_quotes
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as s3;

/// v24's list_items_table. v25 adds which receipt ticked a line (plans/072
/// thread 3): ticked_by_expense_id.
const _v24Schema = '''
CREATE TABLE "list_items_table" (
  "id" TEXT NOT NULL, "list_id" TEXT NOT NULL, "name" TEXT NOT NULL,
  "quantity" REAL NOT NULL, "unit" TEXT NOT NULL,
  "checked" INTEGER NOT NULL CHECK ("checked" IN (0, 1)),
  "position" INTEGER NOT NULL, "price_cents" INTEGER, "canonical_item_id" TEXT,
  "added_by" TEXT, "note" TEXT NOT NULL DEFAULT '',
  "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL,
  "for_meal_plan_id" TEXT, "for_chore_id" TEXT,
  PRIMARY KEY ("id"));
''';

void main() {
  test('v24→v25 adds the receipt a line was ticked by, keeping rows', () async {
    final dir = Directory.systemTemp.createTempSync('mitv24');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/mitlist_v24.sqlite';
    final raw = s3.sqlite3.open(path);
    raw.execute(_v24Schema);
    raw.execute(
        "INSERT INTO list_items_table (id,list_id,name,quantity,unit,checked,position,created_at,updated_at,for_chore_id) VALUES "
        "('i1','l1','Milk',1.0,'',1,0,0,0,'c1')");
    raw.execute('PRAGMA user_version = 24;');
    raw.dispose();

    final db = AppDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);

    final rows = await db.getItemsByListOnce('l1');
    expect(rows.single.name, 'Milk');
    expect(rows.single.forChoreId, 'c1');
    expect(rows.single.tickedByExpenseId, isNull);

    await (db.update(db.listItemsTable)..where((t) => t.id.equals('i1')))
        .write(const ListItemsTableCompanion(tickedByExpenseId: Value('e1')));
    expect((await db.getItemsByListOnce('l1')).single.tickedByExpenseId, 'e1');
  });
}
