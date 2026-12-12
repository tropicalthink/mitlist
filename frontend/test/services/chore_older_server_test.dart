import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/services/api_client.dart' show dioProvider;
import 'package:mitlist/services/chore_service.dart';

const _group = '11111111-1111-1111-1111-111111111111';

/// The chore routes on a server with effort and away mode, or on one from
/// before them: it refuses an unknown field with a 400 and has no
/// /chores/away.
class _Server implements HttpClientAdapter {
  final bool knowsEffort;
  final saved = <({String method, Map<String, dynamic> body, String? key})>[];

  _Server({required this.knowsEffort});

  static ResponseBody _json(Object body, int status) => ResponseBody.fromString(
        jsonEncode(body),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    if (options.path.endsWith('/chores/away')) {
      return knowsEffort
          ? _json([
              {
                'user_id': 'u1',
                'starts_on': '2026-12-20',
                'ends_on': '2027-01-03',
              }
            ], 200)
          : _json({'error': 'not_found'}, 404);
    }
    final body = jsonDecode(jsonEncode(options.data)) as Map<String, dynamic>;
    if (body.containsKey('effort') && !knowsEffort) {
      return _json(
          {'error': 'validation_error', 'message': 'invalid request body'},
          400);
    }
    saved.add((
      method: options.method,
      body: body,
      key: options.headers['Idempotency-Key'] as String?,
    ));
    return _json({
      'id': 'c1',
      'group_id': _group,
      'name': body['name'] ?? 'Bathroom',
      if (knowsEffort && body['effort'] != null) 'effort': body['effort'],
      'created_at': '2026-12-11T10:00:00Z',
      'updated_at': '2026-12-11T10:00:00Z',
    }, 200);
  }

  @override
  void close({bool force = false}) {}
}

Future<ChoreService> _serviceFor(_Server server) {
  final dio = Dio(BaseOptions(baseUrl: 'https://mitlist.test/api/v1'))
    ..httpClientAdapter = server;
  final container = ProviderContainer(
    overrides: [dioProvider.overrideWithValue(dio)],
  );
  addTearDown(container.dispose);
  return container.read(choreServiceProviderAsync.future);
}

void main() {
  const req = CreateChoreRequest(groupId: _group, name: 'Bathroom', effort: 3);

  test('a server with effort keeps it', () async {
    final server = _Server(knowsEffort: true);
    final chore = await (await _serviceFor(server))
        .createChore(req, idempotencyKey: 'k1');
    expect(chore.effort, 3);
    expect(server.saved.single.body['effort'], 3);
  });

  test('an older server gets the chore without effort, under a new key',
      () async {
    final server = _Server(knowsEffort: false);
    final service = await _serviceFor(server);
    final chore = await service.createChore(req, idempotencyKey: 'k1');
    expect(chore.name, 'Bathroom');
    expect(server.saved.single.body.containsKey('effort'), isFalse);
    expect(server.saved.single.key, isNot('k1'),
        reason: 'the refusal is kept under the first key');

    await service.updateChoreBody('c1', {'name': 'Bath', 'effort': 1},
        idempotencyKey: 'k2');
    expect(server.saved.last.method, 'PATCH');
    expect(server.saved.last.body, {'name': 'Bath'});
  });

  test('away mode: read on a server with it, absent on an older one', () async {
    final away =
        await (await _serviceFor(_Server(knowsEffort: true))).listAway(_group);
    expect(away, hasLength(1));
    expect(away!.single.covers(DateTime(2026, 12, 25)), isTrue);
    expect(away.single.covers(DateTime(2027, 1, 4)), isFalse);

    expect(
        await (await _serviceFor(_Server(knowsEffort: false))).listAway(_group),
        isNull);
  });
}
