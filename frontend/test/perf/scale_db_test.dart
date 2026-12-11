// Scale harness (plans/064): what the hot local reads and writes cost on a
// household two years in (see two_year_household.dart). Prints PERF lines:
// median and range of 9 runs, statements, rows read and the slowest
// statements. Run with `flutter test test/perf/scale_db_test.dart`.

import 'package:drift/drift.dart' show ApplyInterceptor, DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/services/household_prior_service.dart';
import 'package:mitlist/services/restock_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fakes.dart';
import 'perf_probe.dart';
import 'scale/two_year_household.dart';

class _Remote extends FakeListService {
  @override
  Future<void> flushListNotifications(String listId) async {}
}

void main() {
  late AppDatabase db;
  late QueryCounter queries;

  setUp(() async {
    queries = QueryCounter();
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory().interceptWith(queries),
        closeStreamsSynchronously: true,
      ),
    );
    final watch = Stopwatch()..start();
    final rows = await H.seed(db);
    // ignore: avoid_print
    print('PERF scale seed: $rows rows in ${watch.elapsedMilliseconds} ms');
  });
  tearDown(() => db.close());

  /// Runs [act] [runs] times; prints the median, range, and what the median
  /// run cost in statements and rows.
  Future<void> measure(
    String name,
    Future<void> Function(int run) act, {
    int runs = 9,
  }) async {
    final times = <int>[];
    var statements = 0, rows = 0;
    var slowest = '';
    for (var run = 0; run < runs; run++) {
      queries.reset();
      final watch = Stopwatch()..start();
      await act(run);
      times.add(watch.elapsedMicroseconds);
      if (run == runs ~/ 2) {
        statements = queries.statements.length;
        rows = queries.rowsRead;
        slowest = queries.slowest(4);
      }
    }
    final sorted = [...times]..sort();
    // ignore: avoid_print
    print(
      'PERF scale $name: median ${sorted[runs ~/ 2] ~/ 1000} ms '
      '(${sorted.first ~/ 1000}-${sorted.last ~/ 1000}), '
      'sql=$statements rows=$rows\n$slowest',
    );
  }

  test('two-year household: hot reads and writes', () async {
    final repo = ListRepository(db: db, remote: _Remote(), autoSync: false);
    final prior = HouseholdPriorService(db, clock: () => H.now);
    final restock = RestockService(db, prior: prior);

    await measure(
      'open the weekly shop (300 lines)',
      (_) => repo.watchItemsByList(H.bigListId).first,
    );
    await measure(
      'lists overview (15 lists)',
      (_) => repo.watchListsByGroup(H.groupId).first,
    );
    await measure(
      'purchase revision (per suggestion read)',
      (_) => db.getGroupPurchaseRevision(H.groupId),
    );
    await measure('household prior, rebuilt after a tick', (run) async {
      await db
          .into(db.purchaseHistoryTable)
          .insert(
            PurchaseHistoryTableCompanion.insert(
              id: 'probe-$run',
              groupId: H.groupId,
              purchasedAt: H.now.add(Duration(minutes: run)),
            ),
          );
      await prior.baseContext(H.groupId);
    });
    await measure('running low on the list', (_) async {
      await restock.due(groupId: H.groupId);
    });
    await measure('tick one line', (run) async {
      await repo.updateItemOfflineFirst(
        H.bigListId,
        H.itemId(0, 10 + run),
        const UpdateListItemRequest(checked: true),
      );
    });
    await measure('add one line', (run) async {
      await repo.createItemOfflineFirst(
        H.bigListId,
        CreateListItemRequest(name: 'Probe $run'),
      );
    });
    final finance = FinanceRepository(
      db: db,
      remote: FakeFinanceService(),
      autoSync: false,
    );
    await measure(
      'money timeline (800 expenses)',
      (_) => finance.watchExpensesByGroup(H.groupId).first,
    );
    final pinwall = PinwallRepository(db: db, remote: FakePinwallService());
    await measure(
      'pinwall board (400 notes)',
      (_) => pinwall.watchPosts(H.groupId).first,
    );
    // ignore: avoid_print
    print(
      'PERF scale scans:\n${(await explainScans(db.executor, queries)).join('\n')}',
    );
  });
}
