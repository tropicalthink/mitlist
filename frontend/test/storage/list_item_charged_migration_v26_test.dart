// ignore_for_file: prefer_single_quotes
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as s3;

/// v25's list_items_table. v26 adds which expense already covers a line's
/// price: generated_expense_id.
const _v25Schema = '''
CREATE TABLE "list_items_table" (
  "id" TEXT NOT NULL, "list_id" TEXT NOT NULL, "name" TEXT NOT NULL,
  "quantity" REAL NOT NULL, "unit" TEXT NOT NULL,
  "checked" INTEGER NOT NULL CHECK ("checked" IN (0, 1)),
  "position" INTEGER NOT NULL, "price_cents" INTEGER, "canonical_item_id" TEXT,
  "added_by" TEXT, "note" TEXT NOT NULL DEFAULT '',
  "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL,
  "for_meal_plan_id" TEXT, "for_chore_id" TEXT, "ticked_by_expense_id" TEXT,
  PRIMARY KEY ("id"));
''';

void main() {
  test('v25→v26 adds the expense that covers a line, keeping rows', () async {
    final dir = Directory.systemTemp.createTempSync('mitv25');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/mitlist_v25.sqlite';
    final raw = s3.sqlite3.open(path);
    raw.execute(_v25Schema);
    raw.execute(
        "INSERT INTO list_items_table (id,list_id,name,quantity,unit,checked,position,created_at,updated_at,ticked_by_expense_id) VALUES "
        "('i1','l1','Milk',1.0,'',1,0,0,0,'e0')");
    raw.execute('PRAGMA user_version = 25;');
    raw.dispose();

    final db = AppDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);

    final rows = await db.getItemsByListOnce('l1');
    expect(rows.single.name, 'Milk');
    expect(rows.single.tickedByExpenseId, 'e0');
    expect(rows.single.generatedExpenseId, isNull);

    await (db.update(db.listItemsTable)..where((t) => t.id.equals('i1')))
        .write(const ListItemsTableCompanion(generatedExpenseId: Value('e1')));
    expect((await db.getItemsByListOnce('l1')).single.generatedExpenseId, 'e1');
  });
}
