import 'dart:async';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/services/outbox_coordinator.dart';
import 'package:mitlist/services/retry_backoff.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fakes.dart';
import '../support/quiet_repositories.dart';

// Plans/058 A3. The automatic retry after a pass that left changes queued
// ran every five seconds for as long as the link kept failing. These run
// under testWidgets so the retry timers run on fake time.

/// Stands in for a link to the server: each pass either gets the queued ops
/// through ([getsThrough]) or leaves them all queued, and records when it
/// ran.
class _Link extends ListRepository {
  _Link(this.db) : super(db: db, remote: FakeListService());
  final AppDatabase db;
  bool getsThrough = false;
  final List<DateTime> passes = [];

  @override
  Future<void> drainOutboxOnce() async {
    passes.add(clock.now());
    if (!getsThrough) return;
    for (final op in await db.select(db.outboxOps).get()) {
      await db.deleteOutboxOp(op.id);
    }
  }
}

void main() {
  late AppDatabase db;
  late FakeConnectivityService connectivity;
  late _Link link;
  late OutboxCoordinator coordinator;

  setUp(() {
    db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    connectivity = FakeConnectivityService();
    link = _Link(db);
    coordinator = OutboxCoordinator(
      db: db,
      connectivity: connectivity,
      listRepo: link,
      financeRepo: QuietFinanceRepository(db),
      recipeRepo: QuietRecipeRepository(db),
      choreRepo: QuietChoreRepository(db),
      pinwallRepo: QuietPinwallRepository(db),
      retryBackoff: RetryBackoff(
          base: kOutboxRetryBase, cap: kOutboxRetryCap, random: Random(58)),
    );
  });

  Future<void> queue(String id) =>
      db.enqueueOutbox(id: id, type: 'createItem', payload: const {});

  Future<void> wait(WidgetTester tester, Duration d) async {
    for (var t = Duration.zero; t < d; t += const Duration(seconds: 1)) {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  Future<void> finish(WidgetTester tester) async {
    coordinator.dispose();
    connectivity.dispose();
    await db.close();
    await tester.pump();
  }

  testWidgets('a link that keeps failing is retried less and less often',
      (tester) async {
    await queue('op-1');
    unawaited(coordinator.drain());
    await wait(tester, const Duration(minutes: 10));

    // Before: a pass every 5 s, about 120 in ten minutes.
    expect(link.passes.length, lessThanOrEqualTo(25),
        reason: 'passes in 10 min: ${link.passes.length}');
    final start = link.passes.first;
    final lastFive = link.passes
        .where((p) => p.difference(start) >= const Duration(minutes: 5));
    expect(lastFive, isNotEmpty,
        reason: 'it keeps trying, at most 2 min apart');
    for (var i = 1; i < link.passes.length; i++) {
      expect(link.passes[i].difference(link.passes[i - 1]),
          lessThanOrEqualTo(kOutboxRetryCap + const Duration(seconds: 1)));
    }
    await finish(tester);
  });

  testWidgets('a pass that gets something through starts the backoff over',
      (tester) async {
    await queue('op-1');
    unawaited(coordinator.drain());
    await wait(tester, const Duration(minutes: 5));
    final failing = link.passes.length;

    // The link recovers on its own (no connectivity event): the next
    // retry sends the op, and a change queued after it goes out quickly.
    link.getsThrough = true;
    await wait(tester, kOutboxRetryCap);
    expect(link.passes.length, greaterThan(failing));
    expect(await db.outboxPendingCount(), 0);

    link.getsThrough = false;
    await queue('op-2');
    unawaited(coordinator.drain());
    final before = link.passes.length;
    await wait(tester, kOutboxRetryBase + const Duration(seconds: 1));
    expect(link.passes.length, greaterThan(before),
        reason: 'the first retry after a success comes within the base wait');
    await finish(tester);
  });

  testWidgets('the connection coming back drains at once and resets the wait',
      (tester) async {
    coordinator.start();
    await queue('op-1');
    unawaited(coordinator.drain());
    await wait(tester, const Duration(minutes: 5));

    final before = link.passes.length;
    connectivity.setOnline(true);
    await tester.pump();
    expect(link.passes.length, before + 1);
    await wait(tester, kOutboxRetryBase + const Duration(seconds: 1));
    expect(link.passes.length, greaterThan(before + 1),
        reason: 'the backoff started over');
    await finish(tester);
  });

  testWidgets('nothing is sent before the wait the server asked for',
      (tester) async {
    await queue('op-1');
    connectivity.serverAskedToWait = const Duration(seconds: 60);
    final start = clock.now();

    unawaited(coordinator.drain());
    await wait(tester, const Duration(seconds: 59));
    expect(link.passes, isEmpty);

    connectivity.serverAskedToWait = null;
    await wait(tester, const Duration(seconds: 2));
    expect(link.passes, isNotEmpty);
    expect(link.passes.first.difference(start),
        greaterThanOrEqualTo(const Duration(seconds: 60)));
    await finish(tester);
  });
}
