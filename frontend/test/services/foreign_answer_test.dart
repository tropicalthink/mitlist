import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/api_harness.dart';
import '../support/fake_network.dart';

// Plans/058 A1. A captive portal or a proxy answering in our server's place
// is not an answer from our server: the screen gets the saved copy, the app
// counts the server as unreachable, and no service is handed an HTML page.
void main() {
  const groups = [
    {'id': 'g1', 'name': 'Home'}
  ];
  late ApiHarness h;
  // What the reachability probe finds: behind the same portal or proxy it
  // fails too. Left true, the offline verdict's recovery probe (after a
  // random 0-5 s) could flip it back before the test read it.
  var probeReaches = true;

  setUp(() {
    probeReaches = true;
    h = ApiHarness(
        net: FakeNetwork(routes: {
          'GET /groups': (_) => const FakeReply.ok(groups),
        }),
        probe: () async => probeReaches);
  });
  tearDown(() => h.dispose());

  final foreign = <String, FakeLink>{
    'a captive portal page': const CaptivePortal(),
    'a captive portal redirect': const CaptivePortal(redirect: true),
    'a proxy error page (502)': const ProxyError(502),
    'a proxy error page (504)': const ProxyError(504),
  };

  for (final MapEntry(key: name, value: link) in foreign.entries) {
    test('$name is answered with the saved copy', () async {
      await h.dio.get<Object?>('/groups');
      await pumpEventQueue();
      h.net.link = link;

      final res = await h.dio.get<Object?>('/groups');

      expect(res.data, groups);
      expect(res.extra['fromCache'], isTrue);
    });

    test('$name with nothing saved fails like a lost connection', () async {
      h.net.link = link;

      final err = await failureOf(h.dio.get<Object?>('/groups'));

      expect(err.type, DioExceptionType.connectionError);
      expect(err.response, isNull,
          reason: 'no service may read the HTML page as our answer');
    });

    test('$name, answering a write, is a lost connection too', () async {
      h.net.link = link;

      final err = await failureOf(
          h.dio.post<Object?>('/lists/ops', data: {'ops': <Object>[]}));

      expect(err.type, DioExceptionType.connectionError);
    });

    test('$name counts as not reaching the server', () async {
      h.net.link = link;
      probeReaches = false;

      await failureOf(h.dio.get<Object?>('/lists'));
      await failureOf(h.dio.get<Object?>('/lists'));

      expect(h.connectivity.isKnownOffline, isTrue);
    });
  }

  test('our server\'s own error answers pass through untouched', () async {
    h.net.routes.addAll({
      'GET /a': (_) => const FakeReply(404, {'error': 'not_found'}),
      'GET /b': (_) => const FakeReply(500, {'error': 'internal_error'}),
      'GET /c': (_) => const FakeReply(503, {'error': 'unavailable'}),
      'GET /d': (_) => const FakeReply(409, {'error': 'conflict'}),
    });

    for (final (path, status) in [
      ('/a', 404),
      ('/b', 500),
      ('/c', 503),
      ('/d', 409),
    ]) {
      final err = await failureOf(h.dio.get<Object?>(path));
      expect(err.type, DioExceptionType.badResponse, reason: path);
      expect(err.response?.statusCode, status, reason: path);
      expect(err.response?.data, isA<Map<dynamic, dynamic>>(), reason: path);
    }
    expect(h.connectivity.isKnownOffline, isFalse);
  });

  test('a plain-text 404 from an older server\'s router is still its answer',
      () async {
    // How the app learns a route is missing (POST /lists/ops on a server
    // that predates it): it must stay a 404, not become "offline".
    h.net.routes['POST /lists/ops'] =
        (_) => const FakeReply.text(404, '404 page not found');

    final err = await failureOf(
        h.dio.post<Object?>('/lists/ops', data: {'ops': <Object>[]}));

    expect(err.type, DioExceptionType.badResponse);
    expect(err.response?.statusCode, 404);
  });

  test('our non-JSON answers (a CSV export) are not mistaken for a portal',
      () async {
    h.net.routes['GET /finance/export/csv'] = (_) =>
        const FakeReply.text(200, 'date,amount\n', contentType: 'text/csv');

    final res = await h.dio.get<Object?>('/finance/export/csv');

    expect(res.data, 'date,amount\n');
  });
}
