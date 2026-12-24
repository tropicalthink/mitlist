import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as s3;

// Every schema a phone can be on opens at the current one. The fixtures are
// the whole database as each build created it (sqlite_master, dumped from
// that build's AppDatabase): v17 from app 1.0.1 to 1.0.5, v21 from main
// before the outbox's sent column, v22 from the store release of 2026-12-15
// (with that app's rows in it, see store_version_upgrade_test). Upgraded,
// each must hold what a fresh install holds, table for table and index for
// index, and keep its rows.

void main() {
  // One upgraded and one fresh database, opened one after the other.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  for (final (fixture, version) in const [
    ('schema_v17_app_1_0_5.sql', 17),
    ('schema_v21_main.sql', 21),
    ('schema_v22_store_2026_12_15.sql', 22),
  ]) {
    test(
        'a v$version database from $fixture upgrades to a fresh install\'s '
        'schema and keeps its rows', () async {
      final dir = Directory.systemTemp.createTempSync('mitshipped');
      addTearDown(() => dir.deleteSync(recursive: true));

      final oldPath = '${dir.path}/old.sqlite';
      final raw = s3.sqlite3.open(oldPath);
      raw.execute(File('test/fixtures/drift/$fixture').readAsStringSync());
      raw.execute('''
        INSERT INTO lists_table (id, group_id, name, type, created_at,
          updated_at) VALUES ('l1', 'g1', 'Groceries', 'shopping', 0, 0);
        INSERT INTO list_items_table (id, list_id, name, quantity, unit,
          checked, position, created_at, updated_at)
          VALUES ('i1', 'l1', 'Milk', 1, '', 0, 0, 0, 0);
        INSERT INTO recipes_table (id, title, description, prep_time,
          cook_time, servings, created_at, updated_at)
          VALUES ('r1', 'Soup', '', 10, 30, 4, 0, 0);
        INSERT INTO expenses_table (id, group_id, payer_id, amount,
          description, category, currency, notes, date, created_at)
          VALUES ('e1', 'g1', 'u1', 1200, 'Rent', 'housing', 'EUR', '', 0, 0);
        INSERT INTO outbox_ops (id, type, payload_json, idempotency_key,
          created_at, last_attempt_at, attempt_count, last_error)
          VALUES
          ('unanswered', 'createList', '{}', 'createList:a', 0, 5, 0,
           'timeout'),
          ('queued', 'createList', '{}', 'createList:b', 0, NULL, 0, NULL);
        ${version >= 22 ? "UPDATE outbox_ops SET sent = 1 WHERE id = 'unanswered';" : ''}
        PRAGMA user_version = $version;
      ''');
      raw.dispose();

      final upgraded = AppDatabase(NativeDatabase(File(oldPath)));
      // Reading every table names every column the app knows: a column an
      // upgrade forgot fails here.
      for (final table in upgraded.allTables) {
        await upgraded.select(table).get();
      }
      final item = await (upgraded.select(upgraded.listItemsTable)
            ..where((t) => t.id.equals('i1')))
          .getSingle();
      expect(item.name, 'Milk');
      // v18 added notes as empty text.
      expect(item.note, isEmpty);
      final recipe = await (upgraded.select(upgraded.recipesTable)
            ..where((t) => t.id.equals('r1')))
          .getSingle();
      expect(recipe.totalTime, 0);
      final expense = await (upgraded.select(upgraded.expensesTable)
            ..where((t) => t.id.equals('e1')))
          .getSingle();
      expect(expense.amount, 1200);
      final ops = {
        for (final op in await upgraded.select(upgraded.outboxOps).get())
          op.id: op
      };
      // An op that went out unanswered may be on the server: still sent.
      expect(ops['unanswered']!.sent, isTrue);
      expect(ops['unanswered']!.idempotencyKey, 'createList:a');
      expect(ops['queued']!.sent, isFalse);
      await upgraded.close();

      final freshPath = '${dir.path}/fresh.sqlite';
      final fresh = AppDatabase(NativeDatabase(File(freshPath)));
      await fresh.customSelect('SELECT 1').get();
      final freshVersion = fresh.schemaVersion;
      await fresh.close();

      final a = s3.sqlite3.open(oldPath);
      final b = s3.sqlite3.open(freshPath);
      addTearDown(() {
        a.dispose();
        b.dispose();
      });
      expect(a.select('PRAGMA user_version').first.values.first, freshVersion);
      expect(_schema(a), _schema(b));
    });
  }
}

/// Each table's columns (name, type, not null, default, key) and each
/// index's columns and uniqueness: what queries and writes depend on, not
/// the CREATE text, which ALTER TABLE writes differently.
Map<String, Object> _schema(s3.Database db) {
  final out = <String, Object>{};
  final objects = db.select('SELECT type, name, tbl_name FROM sqlite_master '
      "WHERE name NOT LIKE 'sqlite_%' ORDER BY name");
  for (final o in objects) {
    final name = o['name'] as String;
    if (o['type'] == 'table') {
      out['table $name'] = [
        for (final c in db.select('PRAGMA table_info("$name")'))
          '${c['name']} ${c['type']} notnull=${c['notnull']} '
              'default=${c['dflt_value']} pk=${c['pk']}',
      ]..sort();
    } else if (o['type'] == 'index') {
      final unique = db
          .select('PRAGMA index_list("${o['tbl_name']}")')
          .firstWhere((r) => r['name'] == name)['unique'];
      out['index $name'] = [
        '${o['tbl_name']} unique=$unique',
        for (final c in db.select('PRAGMA index_info("$name")')) c['name'],
      ];
    } else {
      out['${o['type']} $name'] = o['tbl_name'] as Object;
    }
  }
  return out;
}
