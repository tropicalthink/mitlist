import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/services/connectivity_service.dart';
import 'package:mitlist/services/outbox_coordinator.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/api_harness.dart';
import '../support/fake_network.dart';
import '../support/quiet_repositories.dart';

// Plans/058 A3. A change made on a bad network is never lost: whatever the
// link does to it (drops, stalls after the server applied it, a captive
// portal, a proxy error page, a blackhole), it reaches the server exactly
// once and nothing is dead-lettered. Driven through the app's real client,
// list repository and outbox over test/support/fake_network.dart.

const _listId = 'list-1';
const _stamp = '2026-01-01T00:00:00Z';

typedef _Answer = ({int status, Object? body});

/// The list API behind `POST /lists/ops`, with the server's idempotency
/// middleware: an op whose key was seen is answered from the key, never
/// applied again.
class _Server {
  final items = <String, Map<String, dynamic>>{};
  final _answers = <String, _Answer>{};

  /// Times each idempotency key was applied (not replayed).
  final applied = <String, int>{};
  int _ids = 0;

  late final routes = <String, FakeRoute>{
    'GET /healthz': (_) => const FakeReply.text(200, 'ok'),
    'POST /lists/ops': (o) {
      final ops =
          ((o.data as Map)['ops'] as List).cast<Map<dynamic, dynamic>>();
      return FakeReply.ok({
        'results': [
          for (final op in ops)
            _result(_once(op['idempotency_key'] as String?, () {
              return _route(op['method'] as String, op['path'] as String,
                  op['body'] as Map?);
            })),
        ],
      });
    },
  };

  _Answer _once(String? key, _Answer Function() apply) {
    if (key == null) return apply();
    final seen = _answers[key];
    if (seen != null) return seen;
    applied[key] = (applied[key] ?? 0) + 1;
    return _answers[key] = apply();
  }

  Map<String, dynamic> _result(_Answer a) =>
      {'status': a.status, if (a.body != null) 'body': a.body};

  _Answer _route(String method, String path, Map? body) {
    final seg = path.split('/');
    if (method == 'POST' && seg.length == 4 && seg[3] == 'items') {
      final id = 'srv-${++_ids}';
      final item = <String, dynamic>{
        'id': id,
        'list_id': seg[2],
        'name': body!['name'],
        'quantity': body['quantity'],
        'unit': body['unit'] ?? '',
        'checked': false,
        'position': 100 + _ids,
        'created_at': _stamp,
        'updated_at': _stamp,
      };
      items[id] = item;
      return (status: 201, body: item);
    }
    if (method == 'PATCH' && seg.length == 5) {
      final item = items[seg[4]];
      if (item == null) return (status: 404, body: {'error': 'not_found'});
      if (body!['checked'] != null) item['checked'] = body['checked'];
      return (status: 200, body: item);
    }
    return (status: 404, body: {'error': 'not_found'});
  }
}

/// A list of [existing] items, on the server and cached on the device.
Future<ListRepository> _open(ApiHarness h, _Server server,
    {int existing = 5}) async {
  final remote = await h.container.read(listServiceProviderAsync.future);
  await h.db.upsertListsRows([
    ListsTableCompanion(
      id: const Value(_listId),
      groupId: const Value('group-1'),
      name: const Value('Groceries'),
      type: const Value('shopping'),
      createdAt: Value(DateTime.utc(2026)),
      updatedAt: Value(DateTime.utc(2026)),
    ),
  ]);
  for (var i = 0; i < existing; i++) {
    final id = 'old-$i';
    server.items[id] = {
      'id': id,
      'list_id': _listId,
      'name': 'thing $i',
      'quantity': 1,
      'unit': '',
      'checked': false,
      'position': i,
      'created_at': _stamp,
      'updated_at': _stamp,
    };
    await h.db.upsertListItemsRows([
      ListItemsTableCompanion(
        id: Value(id),
        listId: const Value(_listId),
        name: Value('thing $i'),
        quantity: const Value(1.0),
        unit: const Value(''),
        checked: const Value(false),
        position: Value(i),
        createdAt: Value(DateTime.utc(2026)),
        updatedAt: Value(DateTime.utc(2026)),
      ),
    ]);
  }
  return ListRepository(db: h.db, remote: remote, autoSync: false);
}

/// Queues what a shopping trip does: [adds] new items, a tick of each of
/// the [existing] ones and a tick of the first new one.
Future<void> _shop(ListRepository repo,
    {int adds = 20, int existing = 5}) async {
  ListItem? first;
  for (var i = 0; i < adds; i++) {
    final item = await repo.createItemOfflineFirst(
        _listId, CreateListItemRequest(name: 'new $i'));
    first ??= item;
  }
  for (var i = 0; i < existing; i++) {
    await repo.updateItemOfflineFirst(
        _listId, 'old-$i', const UpdateListItemRequest(checked: true));
  }
  await repo.updateItemOfflineFirst(
      _listId, first!.id, const UpdateListItemRequest(checked: true));
}

/// The app's reachability probe, through [client].
Future<bool> _probe(Dio client) =>
    ConnectivityService.probeServer('https://api.test', client: client);

/// Every op the app sent in `POST /lists/ops` requests, as (key, request).
Iterable<Map<dynamic, dynamic>> _sentOps(FakeNetwork net) => [
      for (final r in net.requests)
        if (r.path == 'POST /lists/ops')
          ...((r.body as Map)['ops'] as List).cast<Map<dynamic, dynamic>>(),
    ];

void main() {
  testWidgets(
      'every change reaches the server exactly once through a bad network, '
      'and none is dead-lettered', (tester) async {
    final server = _Server();
    final h = ApiHarness(net: FakeNetwork(routes: server.routes));
    final repo = await _open(h, server);
    await _shop(repo);
    final queued = (await h.db.select(h.db.outboxOps).get()).length;
    expect(queued, 26);

    final weather = <FakeLink>[
      Flaky(dropRate: 0.6, seed: 3),
      const Hang(serverApplies: true),
      const CaptivePortal(),
      const ProxyError(502),
      const CaptivePortal(redirect: true),
      const Hang(),
      const ProxyError(504),
      const Blackhole(),
    ];
    // Three times round: ten tries of the head op, more than the outbox's
    // ten-attempt budget for an op the server keeps refusing.
    for (var cycle = 0; cycle < 3 * weather.length; cycle++) {
      h.net.link = weather[cycle % weather.length];
      await pumpUntilDone(tester, repo.drainOutboxOnce());
      await tester.pump(const Duration(seconds: 6)); // past the op backoff
    }
    final ops = await h.db.select(h.db.outboxOps).get();
    final burned =
        ops.fold<int>(0, (m, op) => op.attemptCount > m ? op.attemptCount : m);
    expect(burned, 0, reason: 'attempts spent by the worst op: $burned');
    expect(await h.db.outboxFailedCount(), 0, reason: 'dead-lettered ops');

    h.net.link = const Healthy();
    for (var i = 0; i < 4; i++) {
      await pumpUntilDone(tester, repo.drainOutboxOnce());
      await tester.pump(const Duration(seconds: 6));
    }

    expect(await h.db.select(h.db.outboxOps).get(), isEmpty);
    final added = server.items.values
        .where((i) => (i['name'] as String).startsWith('new '))
        .map((i) => i['name'])
        .toList();
    expect(added, hasLength(20), reason: 'no add lost, none duplicated');
    expect(added.toSet(), hasLength(20));
    expect(
        server.items.values.where((i) => i['checked'] == true), hasLength(6));
    expect(server.applied, hasLength(queued),
        reason: 'one key per change, kept across every retry');
    expect(server.applied.values, everyElement(1));
    expect(_sentOps(h.net).map((op) => op['idempotency_key']),
        everyElement(isNotNull));
    await h.dispose();
  });

  testWidgets(
      'a proxy whose backend is down for ten minutes costs few requests and '
      'loses nothing', (tester) async {
    final server = _Server();
    final net = FakeNetwork(routes: server.routes);
    final probe = Dio()..httpClientAdapter = net;
    final h = ApiHarness(
      net: net,
      probe: () => _probe(probe),
    );
    h.interface.set([ConnectivityResult.wifi]);
    final repo = await _open(h, server);
    final coordinator = OutboxCoordinator(
      db: h.db,
      connectivity: h.connectivity,
      listRepo: repo,
      financeRepo: QuietFinanceRepository(h.db),
      recipeRepo: QuietRecipeRepository(h.db),
      choreRepo: QuietChoreRepository(h.db),
      pinwallRepo: QuietPinwallRepository(h.db),
    );
    coordinator.start();
    await repo.createItemOfflineFirst(
        _listId, const CreateListItemRequest(name: 'oat milk'));
    net.link = const ProxyError(502);

    await pumpUntilDone(tester, coordinator.drain());
    for (var s = 0; s < 600; s++) {
      await tester.pump(const Duration(seconds: 1));
    }
    final sent = net.requests.length;
    // Before: a drain every 5 s until the op was dead-lettered after ten.
    expect(sent, lessThanOrEqualTo(30), reason: 'requests in 10 min: $sent');
    expect(await h.db.outboxFailedCount(), 0);

    net.link = const Healthy();
    for (var s = 0; s < 180; s++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(await h.db.select(h.db.outboxOps).get(), isEmpty,
        reason: 'it went out once the server was back');
    expect(server.items.values.where((i) => i['name'] == 'oat milk'),
        hasLength(1));

    coordinator.dispose();
    await h.dispose();
    await tester.pump();
  });
}
