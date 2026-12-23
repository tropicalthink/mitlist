// Two phones edit one list on bad networks (plans/064): lost replies the
// server applied, dropped requests, no route. Whatever happens in between,
// once both are back on a good network every item either phone added is on
// the server exactly once, every tick holds, and both phones show what the
// server has. The server answers each op once per idempotency key, as the
// API's middleware does: a retry of the same op gets the first answer, the
// same key with another body gets a 409.

import 'dart:async';
import 'dart:convert';
import 'dart:math';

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
import '../support/offline_app.dart';

class _IdempotentServer extends HouseholdServer {
  final Map<String, ({String hash, Map<String, dynamic> result})> _answered =
      {};
  int replays = 0;
  final List<String> keyReusedWithOtherBody = [];

  @override
  Map<String, dynamic> applyOp(Map<String, dynamic> op) {
    final key = op['idempotency_key'] as String?;
    if (key == null || key.isEmpty) return super.applyOp(op);
    final hash = jsonEncode([op['method'], op['path'], op['body']]);
    final first = _answered[key];
    if (first != null) {
      if (first.hash != hash) {
        keyReusedWithOtherBody.add(key);
        return {
          'status': 409,
          'body': {
            'error': 'idempotency key was already used for a different request'
          },
        };
      }
      replays++;
      return first.result;
    }
    final result = super.applyOp(op);
    if ((result['status'] as int) < 500) {
      _answered[key] = (hash: hash, result: result);
    }
    return result;
  }
}

class _Phone {
  _Phone(this.name, this.db, this.net, this.repo);
  final String name;
  final AppDatabase db;
  final FakeNetwork net;
  final ListRepository repo;

  static Future<_Phone> open(String name, HouseholdServer server) async {
    final net = FakeNetwork(routes: server.routes());
    final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    addTearDown(db.close);
    final dio = Dio(BaseOptions(
      baseUrl: 'https://api.test/api/v1',
      connectTimeout: const Duration(seconds: 4),
      receiveTimeout: const Duration(seconds: 4),
    ))
      ..httpClientAdapter = net;
    final container =
        ProviderContainer(overrides: [dioProvider.overrideWithValue(dio)]);
    addTearDown(container.dispose);
    final remote = await container.read(listServiceProviderAsync.future);
    return _Phone(
        name, db, net, ListRepository(db: db, remote: remote, autoSync: false));
  }

  Future<List<ListItemsTableData>> items() =>
      db.getItemsByListOnce(Household.listId);
}

/// Runs [work] on the fake clock until it ends; errors are the network's.
Future<void> _run(WidgetTester tester, Future<Object?> Function() work) async {
  var finished = false;
  unawaited(work()
      .then<void>((_) {}, onError: (Object _) {})
      .whenComplete(() => finished = true));
  while (!finished) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('a word linked after its add went out unanswered is added once',
      (tester) async {
    final server = _IdempotentServer();
    final phone = await _Phone.open('A', server);
    await _run(tester, () => phone.repo.refreshItems(Household.listId));
    final item = await phone.repo.createItemOfflineFirst(
        Household.listId, const CreateListItemRequest(name: 'Rye bread'));

    // The add reaches the server; its answer is lost.
    phone.net.link = const Hang(serverApplies: true);
    await _run(tester, phone.repo.drainOutboxOnce);
    // The resolver links the word meanwhile.
    await phone.repo.setCanonicalItemIdLocal(
        Household.listId, item.id, '00000000-0000-4000-8000-000000000001');

    phone.net.link = const Healthy();
    await tester.pump(const Duration(minutes: 3));
    await _run(tester, phone.repo.drainOutboxOnce);
    await _run(tester, () => phone.repo.refreshItems(Household.listId));

    expect(server.items.values.where((i) => i['name'] == 'Rye bread'),
        hasLength(1));
    expect([for (final i in await phone.items()) i.name]..sort(),
        [Household.itemName, 'Rye bread']..sort());
    expect([
      for (final op in await phone.db.select(phone.db.outboxOps).get())
        '${op.type} ${op.lastError}'
    ], isEmpty);
    expect(server.keyReusedWithOtherBody, isEmpty);
    phone.repo.dispose();
    await tester.pump(const Duration(seconds: 10));
  });

  for (final seed in [1, 2, 3, 4, 5, 6, 7, 8]) {
    testWidgets(
        'two phones on bad networks end the same, every add once '
        '(seed $seed)', (tester) async {
      final random = Random(seed);
      final server = _IdempotentServer();
      final phones = [
        await _Phone.open('A', server),
        await _Phone.open('B', server),
      ];
      for (final phone in phones) {
        await _run(tester, () => phone.repo.refreshItems(Household.listId));
      }
      final links = <FakeLink Function()>[
        () => const Healthy(latency: Duration(milliseconds: 120)),
        () => const NoRoute(),
        () => const Hang(serverApplies: true),
        () => const Hang(),
        () => Flaky(dropRate: 0.4, seed: random.nextInt(1000)),
      ];

      final added = <String>[];
      final ticked = <String>{};
      var canonical = 0;
      for (var step = 0; step < 90; step++) {
        final phone = phones[random.nextInt(2)];
        final roll = random.nextInt(12);
        final local = await phone.items();
        if (roll < 4) {
          final name = '${phone.name}-$step';
          await phone.repo.createItemOfflineFirst(
              Household.listId, CreateListItemRequest(name: name));
          added.add(name);
        } else if (roll < 6 && local.any((i) => !i.checked)) {
          final open = local.where((i) => !i.checked).toList();
          final item = open[random.nextInt(open.length)];
          await phone.repo.updateItemOfflineFirst(Household.listId, item.id,
              const UpdateListItemRequest(checked: true));
          ticked.add(item.name);
        } else if (roll < 7 && local.isNotEmpty) {
          final item = local[random.nextInt(local.length)];
          await phone.repo.updateItemOfflineFirst(Household.listId, item.id,
              UpdateListItemRequest(quantity: 2.0 + random.nextInt(8)));
        } else if (roll < 8 && local.isNotEmpty) {
          // The resolver links a word to its catalog item after the add.
          final item = local.last;
          await phone.repo.setCanonicalItemIdLocal(Household.listId, item.id,
              '00000000-0000-4000-8000-${(++canonical).toString().padLeft(12, '0')}');
        } else if (roll < 11) {
          phone.net.link = links[random.nextInt(links.length)]();
          await _run(tester, phone.repo.drainOutboxOnce);
        } else {
          phone.net.link = links[random.nextInt(links.length)]();
          await _run(tester, () => phone.repo.refreshItems(Household.listId));
        }
      }

      // Both back on a good network: drain until nothing is left to send,
      // past every backoff, then read the list again.
      for (final phone in phones) {
        phone.net.link = const Healthy(latency: Duration(milliseconds: 120));
      }
      for (var round = 0; round < 30; round++) {
        var left = 0;
        for (final phone in phones) {
          await _run(tester, phone.repo.drainOutboxOnce);
          left += (await phone.db.select(phone.db.outboxOps).get()).length;
        }
        if (left == 0) break;
        await tester.pump(const Duration(minutes: 3));
      }
      for (final phone in phones) {
        await _run(tester, () => phone.repo.refreshItems(Household.listId));
      }

      final onServer = server.items.values.toList();
      final names = [for (final item in onServer) item['name'] as String];
      for (final name in added) {
        expect(names.where((n) => n == name), hasLength(1),
            reason: '$name is on the server once');
      }
      for (final name in ticked) {
        expect(onServer.firstWhere((i) => i['name'] == name)['checked'], isTrue,
            reason: '$name stays ticked');
      }
      expect(server.keyReusedWithOtherBody, isEmpty,
          reason: 'a retry sends what the first try sent');
      final want = {
        for (final item in onServer)
          '${item['id']} ${item['name']} ${item['checked']}',
      };
      for (final phone in phones) {
        final left = await phone.db.select(phone.db.outboxOps).get();
        expect(left, isEmpty,
            reason: 'phone ${phone.name} sent everything: '
                '${[for (final op in left) '${op.type} ${op.lastError}']}');
        final have = {
          for (final item in await phone.items())
            '${item.id} ${item.name} ${item.checked}',
        };
        expect(have, want, reason: 'phone ${phone.name} shows the server');
      }
      for (final phone in phones) {
        phone.repo.dispose();
      }
      await tester.pump(const Duration(seconds: 10));
      // ignore: avoid_print
      print('STRESS seed $seed: ${added.length} adds, ${ticked.length} '
          'ticks, ${server.replays} replays, '
          '${server.items.length} items on the server');
    });
  }
}
