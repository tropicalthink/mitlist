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
/// middleware keeps that answer under the request's key, gives it again, and
/// refuses the key for any other body. [updated], it takes every field.
class _V105Pinwall implements HttpClientAdapter {
  static const _fields = {'group_id', 'content', 'remind_at'};

  bool updated = false;
  final accepted = <Map<String, dynamic>>[];
  final _kept = <String, ({String body, Object answer, int status})>{};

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
    if (_kept[key] case final kept?) {
      return kept.body == jsonEncode(body)
          ? _json(kept.answer, kept.status)
          : ResponseBody.fromString(
              'idempotency key was already used for a different request', 409);
    }
    ResponseBody answer(Object answer, int status) {
      if (key != null) {
        _kept[key] = (body: jsonEncode(body), answer: answer, status: status);
      }
      return _json(answer, status);
    }

    if (!updated && !_fields.containsAll(body.keys)) {
      return answer(
          {'error': 'validation_error', 'message': 'invalid JSON body'}, 400);
    }
    accepted.add(body);
    return answer({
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

  test('a coloured note is posted without its colour', () async {
    final server = _V105Pinwall();
    final container = ProviderContainer(overrides: [
      dioProvider.overrideWithValue(Dio(
          BaseOptions(baseUrl: '${ApiConfig.baseUrl}${ApiConfig.apiPrefix}'))
        ..httpClientAdapter = server),
    ]);
    addTearDown(container.dispose);
    final pinwall = await container.read(pinwallServiceProviderAsync.future);

    for (final op in ['op-1', 'op-1', 'op-2']) {
      await pinwall.createPost(_groupId,
          content: op, color: 'mint', idempotencyKey: op);
    }
    await pinwall.createPost(_groupId,
        content: 'With a chore',
        color: 'mint',
        linkedEntityType: 'chore',
        linkedEntityId: _choreId,
        idempotencyKey: 'op-3');

    expect([for (final note in server.accepted) note['content']],
        ['op-1', 'op-2', 'With a chore']);
    expect(server.accepted.any((n) => n.containsKey('color')), isFalse);
  });

  // The app remembered that the server took no colour and sent the next note
  // without one, under another key. Its answer lost and the app opened again,
  // the note went out with its colour under the first key: pinned twice.
  test('a note sent again is the same note, wherever the update falls',
      () async {
    final server = _V105Pinwall();
    Future<void> Function(String op) openedApp() {
      final container = ProviderContainer(overrides: [
        dioProvider.overrideWithValue(Dio(
            BaseOptions(baseUrl: '${ApiConfig.baseUrl}${ApiConfig.apiPrefix}'))
          ..httpClientAdapter = server),
      ]);
      addTearDown(container.dispose);
      return (op) async => (await container
              .read(pinwallServiceProviderAsync.future))
          .createPost(_groupId, content: op, color: 'mint', idempotencyKey: op);
    }

    final before = openedApp();
    await before('before the update');
    server.updated = true;
    await before('after the update');

    // Neither answer arrived: the queue sends both again.
    final again = openedApp();
    await again('after the update');
    await again('before the update');

    expect([for (final note in server.accepted) note['content']],
        ['before the update', 'after the update']);
    expect(server.accepted.last['color'], 'mint');
  });
}
