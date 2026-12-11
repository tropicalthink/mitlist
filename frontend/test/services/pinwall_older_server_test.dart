import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/config/api_config.dart';
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/services/api_client.dart' show dioProvider;

const _groupId = '11111111-1111-1111-1111-111111111111';
const _choreId = '33333333-3333-3333-3333-333333333333';

/// A self-hosted v1.0.5 server's POST /pinwall/posts: it decodes the body
/// with DisallowUnknownFields and knows no linked entity, so a link fails
/// the whole request with a 400 "invalid JSON body". Its idempotency
/// middleware keeps that answer under the request's key and refuses the key
/// for any other body.
class _V105Pinwall implements HttpClientAdapter {
  static const _fields = {'group_id', 'content', 'remind_at'};

  final accepted = <Map<String, dynamic>>[];
  final _keys = <String, String>{};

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
    final body = Map<String, dynamic>.from(options.data as Map);
    final key = options.headers['Idempotency-Key'] as String?;
    if (key != null) {
      final seen = _keys.putIfAbsent(key, () => jsonEncode(body));
      if (seen != jsonEncode(body)) {
        return ResponseBody.fromString(
            'idempotency key was already used for a different request', 409);
      }
    }
    if (!_fields.containsAll(body.keys)) {
      return _json(
          {'error': 'validation_error', 'message': 'invalid JSON body'}, 400);
    }
    accepted.add(body);
    return _json({
      'id': '44444444-4444-4444-4444-444444444444',
      'group_id': body['group_id'],
      'user_id': 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
      'content': body['content'],
      'created_at': '2026-12-11T09:00:00Z',
    }, 201);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The note was refused for good: the outbox gave up on it after the 400.
  test(
      'a note linked to a chore is posted on a v1.0.5 server, without the link',
      () async {
    final server = _V105Pinwall();
    final container = ProviderContainer(overrides: [
      dioProvider.overrideWithValue(Dio(
          BaseOptions(baseUrl: '${ApiConfig.baseUrl}${ApiConfig.apiPrefix}'))
        ..httpClientAdapter = server),
    ]);
    addTearDown(container.dispose);
    final pinwall = await container.read(pinwallServiceProviderAsync.future);

    final post = await pinwall.createPost(_groupId,
        content: 'Take the bins out',
        linkedEntityType: 'chore',
        linkedEntityId: _choreId,
        idempotencyKey: 'op-1');

    expect(post.content, 'Take the bins out');
    expect(server.accepted, [
      {'group_id': _groupId, 'content': 'Take the bins out'},
    ]);
  });
}
