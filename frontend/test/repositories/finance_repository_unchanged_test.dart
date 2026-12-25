import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;

// Opening Money refreshes the household's expenses (plans/064). When the
// server says nothing changed and nothing changed here either, the rows are
// left alone: no rewrite of up to 500 rows, no redraw. A write made here in
// between still gets the full merge.
void main() {
  const groupId = '11111111-1111-1111-1111-111111111111';
  Map<String, dynamic> expense(String id) => {
        'id': id,
        'group_id': groupId,
        'payer_id': 'a',
        'amount': 4250,
        'currency': 'EUR',
        'description': 'Groceries',
        'category': 'food',
        'date': '2026-12-01T10:00:00Z',
        'created_at': '2026-12-01T10:00:00Z',
        'updated_at': '2026-12-01T10:00:00Z',
      };

  late AppDatabase db;
  late FinanceRepository repo;
  var version = 1;
  int asOf() => version;
  var notModified = 0;
  Future<void> Function()? travels;

  setUp(() async {
    version = 1;
    notModified = 0;
    travels = null;
    db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..interceptors
          .add(InterceptorsWrapper(onRequest: (options, handler) async {
        final version = asOf();
        if (options.path == '/expenses') await travels?.call();
        final tag = '"${options.path}-$version"';
        if (options.headers['If-None-Match'] == tag) {
          notModified++;
          handler.resolve(Response(requestOptions: options, statusCode: 304));
          return;
        }
        handler.resolve(Response(
          requestOptions: options,
          statusCode: 200,
          headers: Headers.fromMap({
            'etag': [tag]
          }),
          data: options.path == '/expenses'
              ? [for (var i = 0; i < version; i++) expense('e$i')]
              : <String, dynamic>{'balances': []},
        ));
      }));
    final container = ProviderContainer(
      overrides: [dioProvider.overrideWithValue(dio)],
    );
    addTearDown(container.dispose);
    final service = await container.read(financeServiceProviderAsync.future);
    repo = FinanceRepository(db: db, remote: service, autoSync: false);
  });

  tearDown(() => db.close());

  // Told twice in one moment that something changed, the app asked twice, and
  // the two answers crossed: neither is written over the other, and the
  // third question gets "unchanged" since the second answer, which was not
  // applied. A housemate's expense was missing until the next change.
  test('unchanged since an answer that was left out is not nothing', () async {
    final roads = [Completer<void>(), Completer<void>()];
    final way = roads.iterator;
    travels = () async {
      if (way.moveNext()) await way.current.future;
    };
    final first = repo.refreshGroup(groupId, limit: 500);
    await pumpEventQueue();
    version = 2;
    final second = repo.refreshGroup(groupId, limit: 500);
    await pumpEventQueue();
    roads[0].complete();
    await first;
    roads[1].complete();
    await second;

    expect((await db.getExpensesByGroupOnce(groupId)).map((e) => e.id),
        unorderedEquals(['e0', 'e1']));
  });

  test('nothing changed anywhere: the rows are not rewritten', () async {
    await repo.refreshGroup(groupId, limit: 500);
    var writes = 0;
    final sub = db.select(db.expensesTable).watch().skip(1).listen((_) {
      writes++;
    });
    await pumpEventQueue();

    await repo.refreshGroup(groupId, limit: 500);
    await pumpEventQueue();

    expect(notModified, 2, reason: 'expenses and summary both unchanged');
    expect(writes, 0);
    expect((await db.getExpensesByGroupOnce(groupId)).map((e) => e.id), ['e0']);
    await sub.cancel();
  });

  test('a housemate\'s change still arrives', () async {
    await repo.refreshGroup(groupId, limit: 500);
    version = 2;

    await repo.refreshGroup(groupId, limit: 500);

    expect((await db.getExpensesByGroupOnce(groupId)).map((e) => e.id),
        unorderedEquals(['e0', 'e1']));
  });

  test('a write here in between still gets the full merge', () async {
    await repo.refreshGroup(groupId, limit: 500);
    final mine = await repo.createExpenseOfflineFirst(CreateExpenseRequest(
      groupId: groupId,
      payerId: 'a',
      amount: 900,
      baseAmount: 900,
      fxRate: 1,
      description: 'Bread',
      category: 'food',
      currency: 'EUR',
      notes: '',
      date: DateTime.utc(2026, 12, 2),
    ));

    await repo.refreshGroup(groupId, limit: 500);

    expect((await db.getExpensesByGroupOnce(groupId)).map((e) => e.id),
        unorderedEquals(['e0', mine.id]));
  });
}
