import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/response_cache_interceptor.dart';

import '../support/api_harness.dart';
import '../support/fake_network.dart';

// Plans/058 A4. Every request had the same 30 s response budget, so on a
// stalled link a screen with a saved copy waited half a minute to show it.
// Fake time: these run under testWidgets.
void main() {
  const groups = [
    {'id': 'g1', 'name': 'Home'}
  ];

  ApiHarness open() => ApiHarness(
          net: FakeNetwork(routes: {
        'GET /groups': (_) => const FakeReply.ok(groups),
      }));

  Future<void> saveCopy(WidgetTester tester, ApiHarness h) async {
    await pumpUntilDone(tester, h.dio.get<Object?>('/groups'));
    await tester.pump();
  }

  testWidgets('a stalled read with a saved copy shows it within 10 s',
      (tester) async {
    final h = open();
    await saveCopy(tester, h);
    h.net.link = const Hang();

    final (res, took) =
        await pumpUntilDone(tester, h.dio.get<Object?>('/groups'));

    expect(res.data, groups);
    expect(res.extra['fromCache'], isTrue);
    expect(took, lessThanOrEqualTo(const Duration(seconds: 10)),
        reason: 'waited $took');
    await h.dispose();
  });

  testWidgets('a slow read with nothing saved still gets its answer',
      (tester) async {
    final h = open();
    h.net.link = const Healthy(latency: Duration(seconds: 20));

    final (res, took) =
        await pumpUntilDone(tester, h.dio.get<Object?>('/groups'));

    expect(res.data, groups);
    expect(res.extra['fromCache'], isNot(true));
    expect(took, greaterThanOrEqualTo(const Duration(seconds: 20)));
    await h.dispose();
  });

  testWidgets('a refresh that must have the live answer keeps the full budget',
      (tester) async {
    final h = open();
    await saveCopy(tester, h);
    h.net.link = const Healthy(latency: Duration(seconds: 20));

    final (res, _) = await pumpUntilDone(tester,
        ResponseCacheInterceptor.liveOnly(() => h.dio.get<Object?>('/groups')));

    expect(res.data, groups);
    expect(res.extra['fromCache'], isNot(true));
    await h.dispose();
  });

  testWidgets('a write keeps the full budget', (tester) async {
    final h = open();
    h.net.routes['POST /lists'] = (_) => const FakeReply(201, {'id': 'l1'});
    h.net.link = const Healthy(latency: Duration(seconds: 20));

    final (res, _) = await pumpUntilDone(
        tester, h.dio.post<Object?>('/lists', data: {'name': 'Groceries'}));

    expect(res.statusCode, 201);
    await h.dispose();
  });
}
