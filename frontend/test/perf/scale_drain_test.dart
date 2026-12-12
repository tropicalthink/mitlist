// Scale harness (plans/064): a week offline on the household's weekly shop,
// then the drain. Prints PERF lines: requests, drain calls, time on a
// 150 ms link (fake clock) and CPU time; asserts nothing is lost or doubled.
// Run with `flutter test test/perf/scale_drain_test.dart`.

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fake_network.dart';
import 'scale/two_year_household.dart';

void main() {
  testWidgets('scale: a week offline drains whole, once', (tester) async {
    final server = ScaleServer();
    final purchases = <int>[];
    final net = FakeNetwork(
      routes: {
        ...server.routes(),
        'POST /groups/${H.groupId}/grocery/purchases': (r) {
          purchases.add(((r.data as Map)['events'] as List).length);
          return const FakeReply.ok({});
        },
      },
      link: const NoRoute(),
    );
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    await H.seed(db);
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = net;
    final container = ProviderContainer(
      overrides: [dioProvider.overrideWithValue(dio)],
    );
    addTearDown(container.dispose);
    final remote = await container.read(listServiceProviderAsync.future);
    final repo = ListRepository(db: db, remote: remote, autoSync: false);

    // Seven shops offline: 30 ticks, 15 adds and 5 renames each.
    final added = <String>[];
    var tick = 0;
    for (var day = 0; day < 7; day++) {
      for (var i = 0; i < 15; i++) {
        final name = 'Week item $day-$i';
        await repo.createItemOfflineFirst(
          H.bigListId,
          CreateListItemRequest(name: name),
        );
        added.add(name);
      }
      for (var i = 0; i < 30 && tick < H.bigListOpen; i++, tick++) {
        await repo.updateItemOfflineFirst(
          H.bigListId,
          H.itemId(0, tick),
          const UpdateListItemRequest(checked: true),
        );
      }
      for (var i = 0; i < 5; i++) {
        await repo.updateItemOfflineFirst(
          H.bigListId,
          H.itemId(0, 250 + day * 5 + i),
          UpdateListItemRequest(name: 'Renamed $day-$i'),
        );
      }
    }
    final queued = (await db.select(db.outboxOps).get()).length;

    // Back online, 150 ms away. Drain the way the coordinator does: one
    // call, then again while anything is left (it retries on its timer).
    net.link = const Healthy(latency: Duration(milliseconds: 150));
    final start = tester.binding.clock.now();
    final cpu = Stopwatch()..start();
    var calls = 0;
    while ((await db.select(db.outboxOps).get()).isNotEmpty && calls < 50) {
      calls++;
      final done = repo.drainOutboxOnce();
      var finished = false;
      unawaited(done.whenComplete(() => finished = true));
      while (!finished) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }
    cpu.stop();
    final elapsed = tester.binding.clock.now().difference(start);
    final left = (await db.select(db.outboxOps).get()).length;
    final byPath = <String, int>{};
    for (final r in net.requests) {
      final key =
          '${r.method} ${r.path.replaceAll(RegExp(r'[0-9a-f]{8}-[0-9a-f-]{27}'), ':id')}';
      byPath[key] = (byPath[key] ?? 0) + 1;
    }
    // ignore: avoid_print
    print(
      'PERF scale week offline: $queued ops queued, $calls drain calls, '
      '${net.requests.length} requests $byPath, '
      '${elapsed.inMilliseconds} ms on a 150 ms link, '
      'cpu ${cpu.elapsedMilliseconds} ms, $left left, '
      'purchase uploads ${purchases.length} carrying ${purchases.fold(0, (a, b) => a + b)} events',
    );

    final onServer = server.items.values.toList();
    for (final name in added) {
      expect(
        onServer.where((i) => i['name'] == name),
        hasLength(1),
        reason: name,
      );
    }
    for (var i = 0; i < tick; i++) {
      expect(server.items[H.itemId(0, i)]!['checked'], isTrue);
    }
    expect(left, 0);
    // A week of ticks goes up in batches, not one request per tick (214
    // requests before plans/064 F2, 84 after).
    expect(net.requests.length, lessThan(120));
  });
}
