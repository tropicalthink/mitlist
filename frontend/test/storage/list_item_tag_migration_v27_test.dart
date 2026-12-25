import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as s3;

/// v26's list_items_table. v27 adds which copy of the server's a line is
/// (server_version, server_tag) and the trigger that forgets it.
const _v26Schema = '''
CREATE TABLE "list_items_table" (
  "id" TEXT NOT NULL, "list_id" TEXT NOT NULL, "name" TEXT NOT NULL,
  "quantity" REAL NOT NULL, "unit" TEXT NOT NULL,
  "checked" INTEGER NOT NULL CHECK ("checked" IN (0, 1)),
  "position" INTEGER NOT NULL, "price_cents" INTEGER, "canonical_item_id" TEXT,
  "added_by" TEXT, "note" TEXT NOT NULL DEFAULT '',
  "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL,
  "for_meal_plan_id" TEXT, "for_chore_id" TEXT, "ticked_by_expense_id" TEXT,
  "generated_expense_id" TEXT,
  PRIMARY KEY ("id"));
CREATE TABLE "lists_table" (
  "id" TEXT NOT NULL, "group_id" TEXT NOT NULL, "name" TEXT NOT NULL,
  "type" TEXT NOT NULL, "item_count" INTEGER,
  "item_preview_json" TEXT NOT NULL DEFAULT '[]',
  "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL,
  PRIMARY KEY ("id"));
INSERT INTO lists_table (id,group_id,name,type,created_at,updated_at)
  VALUES ('l1','g1','Groceries','shopping',0,0);
INSERT INTO list_items_table
  (id,list_id,name,quantity,unit,checked,position,created_at,updated_at)
  VALUES ('i1','l1','Milk',1.0,'',0,0,0,0);
''';

void main() {
  late Directory dir;
  late String path;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('mitv26');
    path = '${dir.path}/mitlist_v26.sqlite';
    s3.sqlite3.open(path)
      ..execute(_v26Schema)
      ..execute('PRAGMA user_version = 26;')
      ..dispose();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> write(AppDatabase db, ListItemsTableCompanion change) =>
      (db.update(db.listItemsTable)..where((t) => t.id.equals('i1')))
          .write(change);

  test('v26→v27 keeps the lines, and knows none of them as the server has it',
      () async {
    final db = AppDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);
    final row = (await db.getItemsByListOnce('l1')).single;
    expect(row.name, 'Milk');
    expect(row.serverVersion, isNull);
    expect(row.serverTag, isNull);
    expect(await db.listTagSums('g1'), isEmpty);
  });

  test('a change made here takes the tag away, whoever writes it', () async {
    final db = AppDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);
    const big = 4503599627370000;
    const server = ListItemsTableCompanion(
        name: Value('Milk'), serverVersion: Value(5), serverTag: Value(big));
    await write(db, server);
    expect(await db.listTagSums('g1'), {'l1': big});

    // The same again, a link this device found, the version of an answer.
    await write(db, server);
    await write(
        db, const ListItemsTableCompanion(canonicalItemId: Value('milk')));
    await write(db, const ListItemsTableCompanion(checked: Value(false)));
    expect(await db.listTagSums('g1'), {'l1': big});

    for (final change in const [
      ListItemsTableCompanion(checked: Value(true)),
      ListItemsTableCompanion(position: Value(3)),
      ListItemsTableCompanion(note: Value('oat')),
      ListItemsTableCompanion(forMealPlanId: Value('m1')),
      ListItemsTableCompanion(generatedExpenseId: Value('e1')),
    ]) {
      await write(db, change);
      final row = (await db.getItemsByListOnce('l1')).single;
      expect(row.serverTag, isNull, reason: '$change');
      expect(row.serverVersion, 5);
      expect(await db.listTagSums('g1'), isEmpty);
      await write(db, server);
    }
  });

  test('a page still running the older app beside this one, and back again',
      () async {
    final first = AppDatabase(NativeDatabase(File(path)));
    await first.getItemsByListOnce('l1');
    await write(first, const ListItemsTableCompanion(serverTag: Value(7)));
    await first.close();
    // The older app opened it: it knows v26, and ticks without a tag in mind.
    s3.sqlite3.open(path)
      ..execute('PRAGMA user_version = 26;')
      ..execute("UPDATE list_items_table SET checked = 1 WHERE id = 'i1'")
      ..dispose();
    final db = AppDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);
    final row = (await db.getItemsByListOnce('l1')).single;
    expect(row.checked, isTrue);
    expect(row.serverTag, isNull);
  });

  test('sums as the server does, past what one number holds', () async {
    final db = AppDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);
    await db.deleteListItemsByIds(['i1']);
    const tag = 4503599627370495; // The highest there is.
    await db.upsertListItemsRows([
      for (var i = 0; i < 3000; i++)
        ListItemsTableCompanion.insert(
          id: 'n$i',
          listId: 'l1',
          name: 'n$i',
          quantity: 1,
          unit: '',
          checked: false,
          position: i,
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
          serverTag: const Value(tag),
        ),
    ]);
    final sum = BigInt.from(tag) * BigInt.from(3000) % BigInt.from(tag + 1);
    expect(await db.listTagSums('g1'), {'l1': sum.toInt()});
  });

  test('reads the server\'s times to the microsecond', () {
    int at(String time) => ListItem.serverMicros(time);
    expect(at('2026-12-25T06:21:41.123456Z') - at('2026-12-25T06:21:41.123Z'),
        456);
    expect(at('2026-12-25T07:21:41.1+01:00'), at('2026-12-25T06:21:41.100Z'));
    expect(at('2026-12-25T06:21:41Z'),
        DateTime.utc(2026, 12, 25, 6, 21, 41).microsecondsSinceEpoch);
  });
}
