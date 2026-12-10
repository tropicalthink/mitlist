import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/connectivity_service.dart';

import '../support/api_harness.dart';
import '../support/fake_network.dart';

// Plans/058 A2. The reachability probe accepted any answer, so a captive
// portal or a proxy's error page read as "the server is back".
void main() {
  const base = 'https://api.test';
  late FakeNetwork net;
  late Dio client;

  setUp(() {
    net = FakeNetwork(routes: {
      'GET /healthz': (_) => const FakeReply.text(200, 'ok'),
    });
    client = Dio(BaseOptions(
      connectTimeout: const Duration(milliseconds: 50),
      receiveTimeout: const Duration(milliseconds: 50),
      validateStatus: (_) => true,
    ))
      ..httpClientAdapter = net;
  });

  Future<bool> probe() => ConnectivityService.probeServer(base, client: client);

  test('our server saying ok is reachable', () async {
    expect(await probe(), isTrue);
    expect(net.served.single.path, 'GET /healthz');
  });

  final notUs = <String, FakeLink>{
    'a captive portal page': const CaptivePortal(),
    'a captive portal redirect': const CaptivePortal(redirect: true),
    'a proxy error page': const ProxyError(502),
    'no route': const NoRoute(),
    'a blackhole': const Blackhole(),
    'a hang': const Hang(),
  };
  for (final MapEntry(key: name, value: link) in notUs.entries) {
    test('$name is not our server', () async {
      net.link = link;
      expect(await probe(), isFalse);
    });
  }

  test('a website that is not mitlist is not our server', () async {
    net.routes['GET /healthz'] = (_) => const FakeReply.text(
        200, '<html><body>Welcome</body></html>',
        contentType: 'text/html');
    expect(await probe(), isFalse);
    net.routes['GET /healthz'] = (_) => const FakeReply(404, {'error': 'x'});
    expect(await probe(), isFalse);
  });

  test('behind a captive portal the app reads as offline', () async {
    net.link = const CaptivePortal();
    final svc = ConnectivityService(
      connectivity: FakeInterface([ConnectivityResult.wifi]),
      reachabilityProbe: probe,
      cacheTtl: Duration.zero,
    );
    addTearDown(svc.dispose);

    await svc.isOnline();
    expect(await svc.isOnline(), isFalse);
    expect(svc.isKnownOffline, isTrue);
  });
}
