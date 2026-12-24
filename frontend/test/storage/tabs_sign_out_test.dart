import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

/// Browser tabs share one database and tell each other of a sign-out through
/// it. The word of an old one stays there.
void main() {
  late sqlite.Database raw;
  final open = <AppDatabase>[];

  AppDatabase page() {
    final db = AppDatabase(DatabaseConnection(
        NativeDatabase.opened(raw, closeUnderlyingOnClose: false),
        closeStreamsSynchronously: true));
    open.add(db);
    return db;
  }

  Future<void> later() => Future<void>.delayed(const Duration(milliseconds: 5));

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    AppDatabase.tabsShareDatabase = true;
    raw = sqlite.sqlite3.openInMemory();
  });

  tearDown(() async {
    AppDatabase.tabsShareDatabase = false;
    for (final db in open) {
      await db.close();
    }
    open.clear();
    raw.dispose();
  });

  test('a page opened after a sign-out keeps the first answers it gets',
      () async {
    await page().clearAllUserData();
    await later();

    final next = page();
    final asked = next.moment;
    await next.transaction(() async {
      expect(next.isCurrent(asked), isTrue);
    });
    expect(next.isCurrent(asked), isTrue);
  });

  test('a sign-out in another tab drops what this one was asking', () async {
    final here = page(), there = page();
    await here.outboxCount();
    await later();
    final asked = here.moment;
    await there.clearAllUserData();

    await here.transaction(() async {
      expect(here.isCurrent(asked), isFalse);
    });
  });
}
