import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/storage/app_database.dart';

void main() {
  tearDown(() => AppDatabase.tabsShareDatabase = false);

  test('a browser makes its database the same way', () async {
    AppDatabase.tabsShareDatabase = true;
    final db = AppDatabase(NativeDatabase.memory());
    expect(await db.outboxCount(), 0);
    await db.close();
  });

  test('a new database is made in one commit, not one for every table',
      () async {
    final dir = Directory.systemTemp.createTempSync('created-at-once');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/new.sqlite');
    final db = AppDatabase(NativeDatabase(file));
    final made = await db
        .customSelect('SELECT count(*) AS n FROM sqlite_master '
            "WHERE name NOT LIKE 'sqlite_%'")
        .getSingle();
    await db.close();
    expect(made.read<int>('n'), greaterThan(40));

    // SQLite counts the commits of a file in bytes 24 to 27 of its header.
    // It was 45: one for each table, index and trigger.
    final header = file.readAsBytesSync().buffer.asByteData();
    expect(header.getUint32(24), lessThanOrEqualTo(3));
  });
}
