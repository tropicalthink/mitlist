// ignore_for_file: prefer_single_quotes
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as s3;

/// v20's recipes_table. v21 only adds total_time: the column appears,
/// existing rows read 0, and a total written afterwards is kept.
const _v20Schema = '''
CREATE TABLE recipes_table (
  id TEXT NOT NULL PRIMARY KEY, title TEXT NOT NULL,
  description TEXT NOT NULL, prep_time INTEGER NOT NULL,
  cook_time INTEGER NOT NULL, servings INTEGER NOT NULL, image_url TEXT,
  visibility TEXT NOT NULL DEFAULT 'private', group_id TEXT,
  tags_json TEXT NOT NULL DEFAULT '[]', created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL);
''';

void main() {
  test('v20→v21 adds recipes_table.total_time, keeping existing rows',
      () async {
    final dir = Directory.systemTemp.createTempSync('mitv20');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/mitlist_v20.sqlite';
    final raw = s3.sqlite3.open(path);
    raw.execute(_v20Schema);
    raw.execute(
        "INSERT INTO recipes_table (id,title,description,prep_time,cook_time,servings,created_at,updated_at) VALUES "
        "('r1','Soup','',10,30,4,0,0)");
    raw.execute('PRAGMA user_version = 20;');
    raw.dispose();

    final db = AppDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);

    final row = await (db.select(db.recipesTable)
          ..where((t) => t.id.equals('r1')))
        .getSingle();
    expect(row.title, 'Soup');
    expect(row.totalTime, 0);

    await (db.update(db.recipesTable)..where((t) => t.id.equals('r1')))
        .write(const RecipesTableCompanion(totalTime: Value(45)));
    final again = await (db.select(db.recipesTable)
          ..where((t) => t.id.equals('r1')))
        .getSingle();
    expect(again.totalTime, 45);
  });
}
