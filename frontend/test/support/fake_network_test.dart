import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_network.dart';

void main() {
  Dio dioOn(FakeNetwork net) => Dio(BaseOptions(
        baseUrl: 'https://api.test/api/v1',
        connectTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 30),
      ))
        ..httpClientAdapter = net;

  test('a healthy link answers from the route table', () async {
    final net = FakeNetwork(routes: {
      'GET /groups': (_) => const FakeReply.ok([
            {'id': 'g1'}
          ]),
    });
    final res = await dioOn(net).get<List<dynamic>>('/groups');
    expect(res.data, [
      {'id': 'g1'}
    ]);
    expect(net.served.single.path, 'GET /groups');
  });

  test('a blackhole times out at the connect budget, not later', () async {
    final net = FakeNetwork(link: const Blackhole());
    final watch = Stopwatch()..start();
    final err = await dioOn(net).get<Object?>('/groups').then<DioException?>(
        (_) => null,
        onError: (Object e) => e as DioException);
    expect(err?.type, DioExceptionType.connectionTimeout);
    expect(watch.elapsed, greaterThanOrEqualTo(const Duration(seconds: 5)));
    expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
  }, timeout: const Timeout(Duration(seconds: 20)));

  test('a hang that applied the write records it as served', () async {
    var applied = 0;
    final net = FakeNetwork(
      link: const Hang(serverApplies: true),
      routes: {
        'POST /lists/ops': (_) => FakeReply.ok({'n': ++applied})
      },
    );
    final dio = dioOn(net)
      ..options.receiveTimeout = const Duration(milliseconds: 50);
    await expectLater(
        dio.post<Object?>('/lists/ops', data: {'a': 1}),
        throwsA(isA<DioException>()
            .having((e) => e.type, 'type', DioExceptionType.receiveTimeout)));
    expect(applied, 1);
    expect(net.served.single.body, {'a': 1});
  });

  test('a captive portal answers 200 with HTML', () async {
    final net = FakeNetwork(link: const CaptivePortal());
    final res = await dioOn(net).get<Object?>('/groups');
    expect(res.statusCode, 200);
    expect(res.data, isA<String>());
    expect(net.served, isEmpty);
  });

  test('a flaky link is repeatable for a seed', () async {
    Future<List<bool>> run() async {
      final net = FakeNetwork(
          link: Flaky(dropRate: 0.5, seed: 1),
          routes: {'GET /x': (_) => const FakeReply.ok({})});
      final dio = dioOn(net);
      return [
        for (var i = 0; i < 20; i++)
          await dio.get<Object?>('/x').then((_) => true, onError: (_) => false)
      ];
    }

    final a = await run();
    expect(await run(), a);
    expect(a, contains(true));
    expect(a, contains(false));
  });
}
