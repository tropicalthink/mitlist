import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fakes.dart';

/// Refuses an upload that carries the event [refusedId], the way the server
/// answers a 400 to a request it will never take.
class _PurchaseServer extends FakeListService {
  String? refusedId;

  @override
  Future<void> recordGroceryPurchases(
      String groupId, List<Map<String, dynamic>> events,
      {String? idempotencyKey}) async {
    if (events.any((event) => event['id'] == refusedId)) {
      final request =
          RequestOptions(path: '/groups/$groupId/grocery/purchases');
      throw DioException(
        requestOptions: request,
        type: DioExceptionType.badResponse,
        response: Response(requestOptions: request, statusCode: 400),
      );
    }
    await super.recordGroceryPurchases(groupId, events,
        idempotencyKey: idempotencyKey);
  }
}

void main() {
  late AppDatabase db;
  late _PurchaseServer server;
  late ListRepository repo;

  setUp(() {
    db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    server = _PurchaseServer();
    repo = ListRepository(db: db, remote: server, autoSync: false);
  });

  tearDown(() => db.close());

  var queued = 0;
  Future<String> queuePurchase(String groupId, {int peers = 0}) async {
    final id = 'event-${queued++}';
    await db.enqueueOutbox(
      id: 'op-$id',
      type: 'recordPurchase',
      payload: {
        'groupId': groupId,
        'events': [
          {
            'id': id,
            'canonical_item': {'id': 'item-$id'},
            'quantity': 1,
            'purchased_at': '2026-12-01T18:00:00.000Z',
            'peers': [
              for (var i = 0; i < peers; i++) {'id': 'peer-$i'}
            ],
          }
        ],
      },
      idempotencyKey: 'recordPurchase:$id',
      entityType: 'groceryPurchase',
      entityId: id,
    );
    return id;
  }

  List<String> sent() => [
        for (final call in server.groceryPurchaseCalls)
          for (final event in call.events) event['id'] as String,
      ];

  test('a week of ticks made offline goes up in a few uploads, each once',
      () async {
    final ids = [for (var i = 0; i < 210; i++) await queuePurchase('g1')];

    await repo.drainOutboxOnce();

    expect(sent(), ids);
    expect(server.groceryPurchaseCalls, hasLength(2));
    expect(await db.select(db.outboxOps).get(), isEmpty);
  });

  test('each household gets its own upload, in queue order', () async {
    final a = await queuePurchase('g1');
    final b = await queuePurchase('g2');
    final c = await queuePurchase('g1');

    await repo.drainOutboxOnce();

    expect([for (final call in server.groceryPurchaseCalls) call.groupId],
        ['g1', 'g2', 'g1']);
    expect(sent(), [a, b, c]);
  });

  test('an upload stays within the server\'s bought-together cap', () async {
    // 250 links at most per upload: 30 + 30 ... a tick with 30 peers each.
    for (var i = 0; i < 10; i++) {
      await queuePurchase('g1', peers: 30);
    }

    await repo.drainOutboxOnce();

    expect(sent(), hasLength(10));
    for (final call in server.groceryPurchaseCalls) {
      final links = call.events
          .fold<int>(0, (sum, event) => sum + (event['peers'] as List).length);
      expect(links, lessThanOrEqualTo(250));
    }
    expect(server.groceryPurchaseCalls.length, lessThan(10));
  });

  test('a server that takes more links gets a trip in one upload', () async {
    // A server that says purchase_peer_links: 2000 (plans/064, D-62).
    repo.purchasePeerLinks = 2000;
    for (var i = 0; i < 40; i++) {
      await queuePurchase('g1', peers: 39);
    }

    await repo.drainOutboxOnce();

    expect(sent(), hasLength(40));
    expect(server.groceryPurchaseCalls, hasLength(1));
  });

  test('one refused purchase does not hold back the others', () async {
    final ids = [for (var i = 0; i < 5; i++) await queuePurchase('g1')];
    server.refusedId = ids[2];

    await repo.drainOutboxOnce();

    expect(sent(), [ids[0], ids[1], ids[3], ids[4]]);
    final left = await db.select(db.outboxOps).get();
    expect(left.where((op) => op.lastError == null), isEmpty);
  });
}
