import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/services/finance_service.dart';

// Money reads the household's expenses and summary on every visit (plans/064).
// A server that tags its answer is asked again with that tag; when it answers
// 304 the app reuses what it holds and knows nothing changed. A server that
// sends no tag is never sent one.
void main() {
  const groupId = '11111111-1111-1111-1111-111111111111';
  final expense = {
    'id': 'e1',
    'group_id': groupId,
    'payer_id': 'a',
    'amount': 4250,
    'currency': 'EUR',
    'description': 'Groceries',
    'category': 'food',
    'date': '2026-12-01T10:00:00Z',
    'created_at': '2026-12-01T10:00:00Z',
    'updated_at': '2026-12-01T10:00:00Z',
  };

  Future<(FinanceService, List<Map<String, dynamic>>)> serve(
      {required bool tags}) async {
    final sent = <Map<String, dynamic>>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        sent.add(Map.of(options.headers));
        final asked = options.headers['If-None-Match'];
        if (tags && asked == '"v1"') {
          handler.resolve(Response(requestOptions: options, statusCode: 304));
          return;
        }
        handler.resolve(Response(
          requestOptions: options,
          statusCode: 200,
          headers: Headers.fromMap({
            if (tags) 'etag': ['"v1"'],
          }),
          data: options.path == '/expenses' ? [expense] : <String, dynamic>{},
        ));
      }));
    final container = ProviderContainer(
      overrides: [dioProvider.overrideWithValue(dio)],
    );
    addTearDown(container.dispose);
    return (await container.read(financeServiceProviderAsync.future), sent);
  }

  test('an unchanged answer is the one the app holds, marked unchanged',
      () async {
    final (service, sent) = await serve(tags: true);

    final first = await service.listExpenses(groupId, limit: 500);
    expect(isUnchangedAnswer(first), isFalse);
    final second = await service.listExpenses(groupId, limit: 500);

    expect(isUnchangedAnswer(second), isTrue);
    expect(identical(first, second), isTrue);
    expect(second.single.id, 'e1');
    expect(sent.last['If-None-Match'], '"v1"');
  });

  test('a server without tags is never asked with one', () async {
    final (service, sent) = await serve(tags: false);

    await service.listExpenses(groupId, limit: 500);
    final second = await service.listExpenses(groupId, limit: 500);

    expect(isUnchangedAnswer(second), isFalse);
    expect(sent.every((h) => !h.containsKey('If-None-Match')), isTrue);
  });
}
