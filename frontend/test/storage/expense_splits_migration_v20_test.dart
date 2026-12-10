// ignore_for_file: prefer_single_quotes
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as s3;

/// v19's expenses_table. v20 only adds splits_json (for "you owe" on the
/// Money rows): the column appears, existing rows read null, and splits
/// written afterwards are kept.
const _v19Schema = '''
CREATE TABLE "expenses_table" (
  "id" TEXT NOT NULL, "group_id" TEXT NOT NULL, "payer_id" TEXT NOT NULL,
  "amount" INTEGER NOT NULL, "base_amount" INTEGER NOT NULL DEFAULT 0,
  "fx_rate" REAL NOT NULL DEFAULT 1.0, "description" TEXT NOT NULL,
  "category" TEXT NOT NULL, "currency" TEXT NOT NULL, "notes" TEXT NOT NULL,
  "date" INTEGER NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER,
  PRIMARY KEY ("id"));
''';

void main() {
  test('v19→v20 adds expenses_table.splits_json, keeping existing rows',
      () async {
    final dir = Directory.systemTemp.createTempSync('mitv19');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/mitlist_v19.sqlite';
    final raw = s3.sqlite3.open(path);
    raw.execute(_v19Schema);
    raw.execute(
        "INSERT INTO expenses_table (id,group_id,payer_id,amount,base_amount,fx_rate,description,category,currency,notes,date,created_at) VALUES "
        "('e1','g1','u1',4000,4000,1.0,'Groceries','food','EUR','',0,0)");
    raw.execute('PRAGMA user_version = 19;');
    raw.dispose();

    final db = AppDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);

    final row = await (db.select(db.expensesTable)
          ..where((t) => t.id.equals('e1')))
        .getSingle();
    expect(row.description, 'Groceries');
    expect(row.splitsJson, isNull);

    await (db.update(db.expensesTable)..where((t) => t.id.equals('e1')))
        .write(const ExpensesTableCompanion(splitsJson: Value('[]')));
    final again = await (db.select(db.expensesTable)
          ..where((t) => t.id.equals('e1')))
        .getSingle();
    expect(again.splitsJson, '[]');
  });
}
