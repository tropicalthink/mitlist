// ignore_for_file: prefer_single_quotes
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as s3;

/// v18's purchase_history_table. v19 only indexes it by list item, so this
/// proves an upgraded install keeps its rows and the per-tick dedupe question
/// stops scanning the whole history.
const _v18Schema = '''
CREATE TABLE "purchase_history_table" (
  "id" TEXT NOT NULL, "group_id" TEXT NOT NULL, "canonical_item_id" TEXT,
  "list_item_id" TEXT, "quantity" REAL NOT NULL DEFAULT 1.0,
  "unit" TEXT NOT NULL DEFAULT '', "version" INTEGER NOT NULL DEFAULT 0,
  "purchased_at" INTEGER NOT NULL,
  PRIMARY KEY ("id"));
''';

void main() {
  test('v18→v19 indexes purchase history by list item, keeping its rows',
      () async {
    final dir = Directory.systemTemp.createTempSync('mitv18');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/mitlist_v18.sqlite';
    final raw = s3.sqlite3.open(path);
    raw.execute(_v18Schema);
    raw.execute(
        "INSERT INTO purchase_history_table (id,group_id,list_item_id,purchased_at) VALUES "
        "('p1','g1','i1',1767225600)");
    raw.execute('PRAGMA user_version = 18;');
    raw.dispose();

    final db = AppDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);

    expect(
      await db.hasPurchaseForListItemSince(
          listItemId: 'i1', since: DateTime.utc(2025, 12, 1)),
      isTrue,
    );
    final plan = await db
        .customSelect("EXPLAIN QUERY PLAN SELECT * FROM purchase_history_table "
            "WHERE list_item_id = 'i1' AND purchased_at >= 0 LIMIT 1")
        .get();
    expect(plan.map((r) => r.read<String>('detail')).join(' '),
        contains('USING INDEX idx_purchase_history_list_item'));
  });
}
