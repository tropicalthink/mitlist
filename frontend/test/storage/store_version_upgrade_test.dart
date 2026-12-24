import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show DatabaseConnection, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as s3;

import '../support/fake_network.dart';
import '../support/offline_app.dart';

// The update people get: the store release of 2026-12-15 (schema v22), used
// online and then offline, updated to this version while its changes were
// still queued. The fixture was written by that release's own code (its
// repositories at 622c73571, against test/support/offline_app.dart), so the
// queued payloads are the ones a phone really holds.

const _fixture = 'test/fixtures/drift/schema_v22_store_2026_12_15.sql';

typedef _Rows = Map<String, List<Map<String, Object?>>>;

List<String> _tables(s3.Database db) => [
      for (final r in db.select('SELECT name FROM sqlite_master '
          "WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name"))
        r['name'] as String
    ];

_Rows _rows(s3.Database db) => {
      for (final t in _tables(db))
        t: [
          for (final r in db.select('SELECT * FROM "$t" ORDER BY rowid')) {...r}
        ]
    };

/// One row in every table the fixture left empty, so no table goes
/// unchecked.
void _fillEmptyTables(s3.Database db) {
  for (final t in _tables(db)) {
    if (db.select('SELECT 1 FROM "$t" LIMIT 1').isNotEmpty) continue;
    final columns = db.select('PRAGMA table_info("$t")');
    db.execute(
      'INSERT INTO "$t" (${columns.map((c) => '"${c['name']}"').join(', ')}) '
      'VALUES (${columns.map((_) => '?').join(', ')})',
      [
        for (final c in columns)
          switch (c['type']) {
            'INTEGER' => 1,
            'REAL' => 1.5,
            _ => (c['name'] as String).endsWith('_json') ? '{}' : 'x',
          }
      ],
    );
  }
}

/// The routes the queued changes need, answering like today's server.
Map<String, FakeRoute> _writeRoutes() {
  var seq = 0;
  final now = DateTime.utc(2026, 12, 22).toIso8601String();
  FakeRoute created([Map<String, Object?> extra = const {}]) =>
      (RequestOptions o) => FakeReply(201, {
            'created_at': now,
            'updated_at': now,
            ...(o.data as Map).cast<String, Object?>(),
            ...extra,
            'id':
                '88888888-8888-4888-8888-${(++seq).toString().padLeft(12, '0')}',
          });
  return {
    'GET /oauth/providers': (_) => const FakeReply.ok({
          'item_links': true,
          'receipt_ink': true,
          'away_handoffs': true,
          'trip_expense_lists': true,
          'meal_plan_entries': true,
          'expense_split_edit': true,
          'purchase_peer_links': 2000,
        }),
    'POST /lists': created(),
    'POST /expenses': created(),
    'PATCH /expenses/${Household.expenseId}': (o) => FakeReply.ok({
          ...HouseholdServer().expense,
          ...(o.data as Map).cast<String, Object?>(),
        }..remove('expected_updated_at')),
    'POST /finance/settlements':
        created(const {'status': 'pending', 'created_by': Household.me}),
    'POST /chores': created(),
    'POST /recipes': created(),
    'POST /recipes/${Household.recipeId}/cooks': (o) => FakeReply(201, {
          ...(o.data as Map).cast<String, Object?>(),
          'recipe_id': Household.recipeId,
          'user_id': Household.me,
        }),
    'POST /meal-plans': created(),
    'POST /pinwall/posts': created(const {'user_id': Household.me}),
    'PUT /pinwall/posts/${Household.postId}/position': (_) =>
        FakeReply.ok(HouseholdServer().post),
  };
}

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    OfflineApp.setUpPlatform();
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = Directory.systemTemp.createTempSync('mitstore');
    path = '${dir.path}/mitlist.sqlite';
    final raw = s3.sqlite3.open(path);
    raw.execute(File(_fixture).readAsStringSync());
    raw.execute('PRAGMA user_version = 22;');
    raw.dispose();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  AppDatabase open() =>
      AppDatabase(DatabaseConnection(NativeDatabase(File(path)),
          closeStreamsSynchronously: true));

  test('every row of every table survives the update, and a second launch',
      () async {
    var raw = s3.sqlite3.open(path);
    _fillEmptyTables(raw);
    final before = _rows(raw);
    raw.dispose();
    expect(before.values.where((rows) => rows.isEmpty), isEmpty);

    for (final launch in ['the update', 'the next launch']) {
      final db = open();
      for (final table in db.allTables) {
        await db.select(table).get();
      }
      await db.close();

      raw = s3.sqlite3.open(path);
      final after = _rows(raw);
      raw.dispose();
      for (final MapEntry(key: table, value: rows) in before.entries) {
        expect(after[table], hasLength(rows.length),
            reason: '$table after $launch');
        for (var i = 0; i < rows.length; i++) {
          // The old columns, as they were; new ones may be beside them.
          expect(
              {for (final c in rows[i].keys) c: after[table]![i][c]}, rows[i],
              reason: '$table row $i after $launch');
        }
      }
    }
  });

  test('changes the old version left queued reach the server once, as queued',
      () async {
    final app = OfflineApp(database: open());
    app.net.routes.addAll(_writeRoutes());
    Object? completedTurn;
    app.net.routes['POST /chores/${Household.choreId}/complete'] = (o) {
      completedTurn = o.queryParameters['assignment_id'];
      return const FakeReply(204);
    };
    final c = ProviderContainer(overrides: app.overrides());
    final queued = await app.db.select(app.db.outboxOps).get();

    // Before anything syncs, what was made offline is still there.
    expect(
        (await app.db.getExpensesByGroupOnce(Household.groupId))
            .map((e) => e.description),
        containsAll(['Queued bill', 'Market run, edited']));
    expect(
        (await app.db.getListsByGroupOnce(Household.groupId))
            .map((l) => l.name),
        containsAll(['Weekly shop', 'Hardware store', 'Unanswered list']));
    await c.read(financeRepositoryProvider.future);

    final coordinator = await c.read(outboxCoordinatorProvider.future);
    // The coordinator starts a pass of its own as the app opens; a drain asked
    // for meanwhile does nothing, so wait each one out.
    for (var pass = 0; pass < 3; pass++) {
      await coordinator.drain();
      while (coordinator.isDraining) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }
    // Each change went out once, under the key the old version gave it: a
    // server that already has one (the unanswered list) answers it again
    // instead of making a second.
    final sent = [
      for (final r in app.net.requests) ...[
        if (r.idempotencyKey != null) r.idempotencyKey,
        if (r.path == 'POST /lists/ops')
          for (final op in (r.body as Map)['ops'] as List)
            (op as Map)['idempotency_key'],
      ]
    ];
    final refused = queued.singleWhere((o) => o.lastError == 'http:400');
    expect(
        sent,
        unorderedEquals([
          for (final o in queued)
            if (o.id != refused.id) o.idempotencyKey
        ]));

    // What the server refused before the update still waits for the person.
    final left = await app.db.select(app.db.outboxOps).get();
    expect(left.map((o) => (o.id, o.lastError)), [(refused.id, 'http:400')]);

    // Ids made on the phone were swapped for the server's on the way out.
    Map<Object?, Object?> body(String path) =>
        app.net.requests.lastWhere((r) => r.path == path).body as Map;
    final items = {
      for (final i in app.server.items.values) i['name']: i,
    };
    expect(items[Household.itemName]!['checked'], isTrue);
    expect(items["Baker's bread"]!['list_id'], Household.listId);
    final hardware = (await app.db.getListsByGroupOnce(Household.groupId))
        .singleWhere((l) => l.name == 'Hardware store');
    expect(hardware.id, startsWith('88888888-'));
    expect(items['Screws']!['list_id'], hardware.id);
    expect(body('POST /meal-plans')['recipe_id'], startsWith('88888888-'));
    expect(body('POST /finance/settlements')['amount'], 2000);
    expect(completedTurn, 'cccccccc-cccc-cccc-cccc-cccccccccccc');

    c.dispose();
    await app.db.close();
  });
}
