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
  // The expense rows put into the database, by id.
  final written = <Object?>[];
  // Reads of the expenses and requests for them, in order.
  final order = <String>[];

  setUp(() async {
    version = 1;
    notModified = 0;
    travels = null;
    written.clear();
    order.clear();
    db = AppDatabase(drift.DatabaseConnection(
        NativeDatabase.memory().interceptWith(_Written(written, order)),
        closeStreamsSynchronously: true));
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..interceptors
          .add(InterceptorsWrapper(onRequest: (options, handler) async {
        final version = asOf();
        if (options.path == '/expenses') {
          order.add('asked');
          await travels?.call();
        }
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

  test('a launch asks before it reads two years of expenses', () async {
    await repo.refreshGroup(groupId, limit: 500);
    expect(order.first, 'asked');

    // From then on the rows are looked at first: a write here while the
    // server is asked must be seen.
    order.clear();
    await repo.refreshGroup(groupId, limit: 500);
    expect(order, ['read', 'asked']);
  });

  test('a housemate\'s change still arrives', () async {
    await repo.refreshGroup(groupId, limit: 500);
    version = 2;

    await repo.refreshGroup(groupId, limit: 500);

    expect((await db.getExpensesByGroupOnce(groupId)).map((e) => e.id),
        unorderedEquals(['e0', 'e1']));
  });

  test('only what an answer changed is written', () async {
    version = 400;
    await repo.refreshGroup(groupId, limit: 500);
    expect(written, hasLength(400));

    written.clear();
    version = 401;
    await repo.refreshGroup(groupId, limit: 500);
    expect(written, ['e400']);

    // An expense that is gone goes, and nothing else is written.
    written.clear();
    version = 399;
    await repo.refreshGroup(groupId, limit: 500);
    expect(written, isEmpty);
    expect(await db.getExpensesByGroupOnce(groupId), hasLength(399));
  });

  // Its change was answered while the list was on its way, so the expense was
  // kept, as the list may be from before it. The next answer says "unchanged":
  // the housemate had deleted it, and it stayed for good.
  test('unchanged since an answer that kept something here is not nothing',
      () async {
    version = 2;
    await repo.refreshGroup(groupId, limit: 500);
    await db.enqueueOutbox(
        id: 'op', type: 'updateExpense', payload: const {}, entityId: 'e1');
    await db.markOutboxAttempt('op');
    version = 1;
    travels = () => db.deleteOutboxOp('op');
    await repo.refreshGroup(groupId, limit: 500);
    expect(await db.getExpensesByGroupOnce(groupId), hasLength(2));

    travels = null;
    await repo.refreshGroup(groupId, limit: 500);
    expect((await db.getExpensesByGroupOnce(groupId)).map((e) => e.id), ['e0']);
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

class _Written extends drift.QueryInterceptor {
  _Written(this.written, this.order);

  final List<Object?> written;
  final List<String> order;

  @override
  Future<List<Map<String, Object?>>> runSelect(
      drift.QueryExecutor executor, String statement, List<Object?> args) {
    if (statement.startsWith('SELECT * FROM "expenses_table"')) {
      order.add('read');
    }
    return super.runSelect(executor, statement, args);
  }

  @override
  Future<void> runBatched(
      drift.QueryExecutor executor, drift.BatchedStatements statements) {
    for (final one in statements.arguments) {
      if (statements.statements[one.statementIndex]
          .startsWith('INSERT INTO "expenses_table"')) {
        written.add(one.arguments.first);
      }
    }
    return super.runBatched(executor, statements);
  }
}
