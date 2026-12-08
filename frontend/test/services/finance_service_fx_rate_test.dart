import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/services/api_client.dart';

void main() {
  test('the live-rate lookup sends the expense date as YYYY-MM-DD', () async {
    final requests = <RequestOptions>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        requests.add(options);
        handler.resolve(Response(
          requestOptions: options,
          statusCode: 200,
          data: {'available': true, 'rate': 1.1},
        ));
      }));
    final container = ProviderContainer(
      overrides: [dioProvider.overrideWithValue(dio)],
    );
    addTearDown(container.dispose);
    final service = await container.read(financeServiceProviderAsync.future);

    final rate = await service.fetchAdvisoryFxRate('EUR', 'USD',
        date: DateTime(2026, 3, 7, 23, 30));

    expect(rate, 1.1);
    expect(requests.single.path, '/fx/rate');
    expect(requests.single.queryParameters,
        {'from': 'EUR', 'to': 'USD', 'date': '2026-03-07'});
  });
}
