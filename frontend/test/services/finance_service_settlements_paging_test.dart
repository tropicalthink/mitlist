import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/services/api_client.dart';

// A household with more settlements than one page still sees an old payment
// waiting for confirmation: the Settlements tab reads them all, not only the
// newest 50, or the oldest pending one could never be confirmed.
void main() {
  test('settlements are read past the first page', () async {
    const groupId = '11111111-1111-1111-1111-111111111111';
    final start = DateTime.utc(2026, 1, 1);
    // Newest first, as the server orders them; the oldest is still pending.
    final all = [
      for (var i = 119; i >= 0; i--)
        {
          'id': 'settlement-$i',
          'group_id': groupId,
          'from_user_id': 'a',
          'to_user_id': 'b',
          'amount': 100,
          'status': i == 0 ? 'pending' : 'confirmed',
          'created_by': 'a',
          'created_at': start.add(Duration(days: i)).toIso8601String(),
        },
    ];
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        final q = options.queryParameters;
        // The server's own clamp (parsePagination): 50 by default, 500 at most.
        var limit = int.tryParse('${q['limit'] ?? ''}') ?? 50;
        if (limit <= 0) limit = 50;
        if (limit > 500) limit = 500;
        final offset = int.tryParse('${q['offset'] ?? ''}') ?? 0;
        handler.resolve(Response(
          requestOptions: options,
          statusCode: 200,
          data: all.skip(offset).take(limit).toList(),
        ));
      }));
    final container = ProviderContainer(
      overrides: [dioProvider.overrideWithValue(dio)],
    );
    addTearDown(container.dispose);
    final service = await container.read(financeServiceProviderAsync.future);

    final settlements = await service.listSettlements(groupId);

    expect(settlements, hasLength(120));
    expect(
        settlements
            .where((s) => s.status == SettlementStatus.pending)
            .map((s) => s.id),
        ['settlement-0']);
  });
}
