import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/services/api_client.dart';

// Two phones pressing "Generate expense" for the same shopping: the server
// records it once and answers the second with the expense it already has
// (200, not 201). The app tells that person so instead of "generated".
void main() {
  Future<Map<String, dynamic>> generate(int status) async {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        handler.resolve(Response(
          requestOptions: options,
          statusCode: status,
          data: {
            'id': 'e1',
            'description': 'Shopping: Groceries',
            'amount': 498,
          },
        ));
      }));
    final container = ProviderContainer(
      overrides: [dioProvider.overrideWithValue(dio)],
    );
    addTearDown(container.dispose);
    final service = await container.read(listServiceProviderAsync.future);
    return service.generateExpense('11111111-1111-1111-1111-111111111111');
  }

  test('a new expense is not already recorded', () async {
    expect((await generate(201))['already_recorded'], isFalse);
  });

  test('the expense another phone recorded is already recorded', () async {
    final answer = await generate(200);
    expect(answer['already_recorded'], isTrue);
    expect(answer['id'], 'e1');
  });
}
