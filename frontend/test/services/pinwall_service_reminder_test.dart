import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/services/api_client.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';
const _postId = '33333333-3333-3333-3333-333333333333';

/// What PUT /pinwall/posts/{id} receives for an edit's reminder.
Future<Map<String, dynamic>> _sentBody(PinwallReminderEdit? reminder) async {
  Map<String, dynamic>? sent;
  final dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
    ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      sent = (options.data as Map).cast<String, dynamic>();
      handler.resolve(Response(
        requestOptions: options,
        statusCode: 200,
        data: {
          'id': _postId,
          'group_id': _groupId,
          'user_id': '22222222-2222-2222-2222-222222222222',
          'content': 'plumber',
          'created_at': '2026-01-02T12:00:00Z',
        },
      ));
    }));
  final container = ProviderContainer(overrides: [
    dioProvider.overrideWithValue(dio),
  ]);
  addTearDown(container.dispose);
  final service = await container.read(pinwallServiceProviderAsync.future);
  await service.updatePost(_groupId, _postId,
      content: 'plumber', reminder: reminder);
  return sent!;
}

void main() {
  test('a reminder time goes out as RFC 3339 UTC', () async {
    final body = await _sentBody((at: DateTime.utc(2030, 1, 4, 9, 30)));
    expect(DateTime.parse(body['remind_at'] as String),
        DateTime.utc(2030, 1, 4, 9, 30));
  });

  test('a cleared reminder goes out as null', () async {
    final body = await _sentBody((at: null));
    expect(body.containsKey('remind_at'), isTrue);
    expect(body['remind_at'], isNull);
  });

  test('an edit without a reminder does not mention it', () async {
    final body = await _sentBody(null);
    expect(body.containsKey('remind_at'), isFalse);
  });
}
