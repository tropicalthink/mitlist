import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/services/connectivity_service.dart';
import 'package:mitlist/services/outbox_coordinator.dart';
import 'package:mitlist/storage/app_database.dart';

class _Wifi implements Connectivity {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async =>
      [ConnectivityResult.wifi];

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream.empty();
}

class _CountingSelects extends QueryInterceptor {
  int selects = 0;

  @override
  Future<List<Map<String, Object?>>> runSelect(
      QueryExecutor executor, String statement, List<Object?> args) {
    selects++;
    return executor.runSelect(statement, args);
  }
}

Future<void> _until(bool Function() done, Duration timeout) async {
  final deadline = DateTime.now().add(timeout);
  while (!done()) {
    if (DateTime.now().isAfter(deadline)) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  // The sync banner used to poll: every 3 s it counted the outbox three
  // times and asked for reachability, which pinged /healthz whenever the
  // cached verdict was older than 8 s. An app left open sent that traffic
  // forever. The banner now follows the outbox and the connectivity verdict
  // as they change.
  test('follows the outbox as it changes and costs nothing while idle',
      () async {
    final counter = _CountingSelects();
    final db = AppDatabase(DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ).interceptWith(counter));
    addTearDown(db.close);
    var probes = 0;
    final connectivity = ConnectivityService(
      connectivity: _Wifi(),
      reachabilityProbe: () async {
        probes++;
        return true;
      },
      cacheTtl: Duration.zero,
    );
    addTearDown(connectivity.dispose);
    final container = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      connectivityServiceProvider.overrideWithValue(connectivity),
      outboxCoordinatorProvider
          .overrideWith((ref) => Completer<OutboxCoordinator>().future),
    ]);
    addTearDown(container.dispose);

    final states = <OutboxState>[];
    container.listen<AsyncValue<OutboxState>>(outboxStateProvider, (_, next) {
      final state = next.valueOrNull;
      if (state != null) states.add(state);
    }, fireImmediately: true);

    await _until(() => states.isNotEmpty, const Duration(seconds: 2));
    expect(states.last.status, OutboxStatus.online);
    expect(states.last.pendingCount, 0);

    await db.enqueueOutbox(id: 'op-1', type: 'createList', payload: {});
    await _until(
        () => states.last.pendingCount == 1, const Duration(seconds: 1));
    expect(states.last.pendingCount, 1,
        reason: 'a queued op reaches the banner without waiting for a poll');
    expect(states.last.status, OutboxStatus.online,
        reason: 'queued but not draining stays quiet');

    final probesBefore = probes;
    final selectsBefore = counter.selects;
    await Future<void>.delayed(const Duration(milliseconds: 3500));
    expect(probes, probesBefore, reason: 'no reachability ping while idle');
    expect(counter.selects, selectsBefore,
        reason: 'no outbox count query while idle');
  });

  test('an unreachable verdict shows the offline banner with the queue',
      () async {
    final db = AppDatabase(DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    final connectivity = ConnectivityService(
      connectivity: _Wifi(),
      reachabilityProbe: () async => true,
      recoveryInterval: const Duration(hours: 1),
    );
    addTearDown(connectivity.dispose);
    final container = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      connectivityServiceProvider.overrideWithValue(connectivity),
      outboxCoordinatorProvider
          .overrideWith((ref) => Completer<OutboxCoordinator>().future),
    ]);
    addTearDown(container.dispose);
    final states = <OutboxState>[];
    container.listen<AsyncValue<OutboxState>>(outboxStateProvider, (_, next) {
      final state = next.valueOrNull;
      if (state != null) states.add(state);
    }, fireImmediately: true);
    await _until(() => states.isNotEmpty, const Duration(seconds: 2));
    await db.enqueueOutbox(id: 'op-1', type: 'createList', payload: {});

    // Two requests failed to connect: the server is gone.
    connectivity.reportRequestOutcome(reachable: false);
    connectivity.reportRequestOutcome(reachable: false);
    await _until(() => states.last.isOffline, const Duration(seconds: 1));
    expect(states.last.status, OutboxStatus.offline);
    expect(states.last.pendingCount, 1);

    connectivity.reportRequestOutcome(reachable: true);
    await _until(() => !states.last.isOffline, const Duration(seconds: 1));
    expect(states.last.status, OutboxStatus.online);
  });
}
