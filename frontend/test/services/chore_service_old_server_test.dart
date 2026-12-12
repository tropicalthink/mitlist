import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/providers/chore_provider.dart';

import '../support/api_harness.dart';
import '../support/fake_network.dart';

// A server from before a chore tap could say which turn and when refuses
// the unknown field (400), and its idempotency middleware keeps that answer
// under the key: the same key with another body is answered 409. Done and
// Skip must still reach it.
void main() {
  late ApiHarness h;
  final firstBody = <String, String>{};

  FakeReply oldServer(RequestOptions r, Set<String> known) {
    final body = jsonEncode(r.data);
    final key = r.headers['Idempotency-Key'] as String?;
    if (key != null) {
      final first = firstBody.putIfAbsent(key, () => body);
      if (first != body) {
        return const FakeReply(409, {
          'error': 'idempotency key was already used for a different request'
        });
      }
    }
    final fields = r.data is Map ? (r.data as Map).keys : const <Object>[];
    if (fields.any((f) => !known.contains(f))) {
      return const FakeReply(400, {'error': 'invalid request body'});
    }
    return const FakeReply(204);
  }

  setUp(() {
    firstBody.clear();
    h = ApiHarness(
        net: FakeNetwork(routes: {
      // v1.0.5: notes only.
      'POST /chores/c1/complete': (r) => oldServer(r, {'notes'}),
      'POST /chores/c1/skip': (r) => oldServer(r, {'skip_reason'}),
    }));
  });
  tearDown(() => h.dispose());

  test('Done reaches a server that does not know the turn fields', () async {
    final chores = await h.container.read(choreServiceProviderAsync.future);

    await chores.completeChore('c1',
        assignmentId: 'a1',
        completedAt: DateTime.now(),
        idempotencyKey: 'completeChore:c1:op1');
  });

  test('Skip reaches a server that does not know assignment_id on skip',
      () async {
    final chores = await h.container.read(choreServiceProviderAsync.future);

    await chores.skipChore('c1',
        assignmentId: 'a1', idempotencyKey: 'skipChore:c1:op1');
  });
}
