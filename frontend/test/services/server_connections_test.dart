import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/dio_platform.dart';

/// A server that notes the connection each request came on, and can let the
/// next ones die without an answer, as a connection does that a network has
/// forgotten.
class _Server {
  late final HttpServer _http;
  final ports = <int>[];
  final bodies = <String>[];
  var dying = 0;

  Future<void> start() async {
    _http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _http.listen((request) async {
      ports.add(request.connectionInfo!.remotePort);
      bodies.add(await utf8.decodeStream(request));
      if (dying > 0) {
        dying--;
        (await request.response.detachSocket(writeHeaders: false)).destroy();
        return;
      }
      request.response.write('ok');
      await request.response.close();
    });
  }

  Dio client() {
    final dio = Dio(BaseOptions(
        baseUrl: 'http://127.0.0.1:${_http.port}',
        connectTimeout: const Duration(seconds: 5)));
    configureDioForPlatform(dio);
    return dio;
  }

  Future<void> stop() => _http.close(force: true);
}

void main() {
  late _Server server;
  setUp(() async {
    renewServerConnections();
    server = _Server();
    await server.start();
  });
  tearDown(() => server.stop());

  test('two clients and two taps some seconds apart are on one connection',
      () async {
    await server.client().get<String>('/a');
    // Dio on its own would have closed it by now.
    await Future<void>.delayed(const Duration(seconds: 4));
    await server.client().get<String>('/b');
    expect(server.ports.toSet(), hasLength(1));
  });

  test('closing one client leaves the others their connection', () async {
    final first = server.client();
    await first.get<String>('/a');
    first.close(force: true);
    await server.client().get<String>('/b');
    expect(server.ports.toSet(), hasLength(1));
  });

  test('another network, another connection', () async {
    final dio = server.client();
    await dio.get<String>('/a');
    renewServerConnections();
    await dio.get<String>('/b');
    expect(server.ports.toSet(), hasLength(2));
  });

  test('a request that finds its connection dead goes out once more', () async {
    final dio = server.client();
    await dio.get<String>('/a');
    server.dying = 1;
    final answer = await dio.get<String>('/b');
    expect(answer.data, 'ok');
    expect(server.ports, hasLength(3));
    expect(server.ports[1], server.ports[0]);
    expect(server.ports[2], isNot(server.ports[0]));
  });

  test('a write with a key goes out again whole', () async {
    final dio = server.client();
    server.dying = 1;
    await dio.post<String>('/items',
        data: {'name': 'Milk'},
        options: Options(headers: {'Idempotency-Key': 'k1'}));
    expect(server.bodies, ['{"name":"Milk"}', '{"name":"Milk"}']);
  });

  test('once more, not for ever', () async {
    server.dying = 5;
    await expectLater(
        server.client().get<String>('/a'), throwsA(isA<DioException>()));
    expect(server.ports, hasLength(2));
  });

  test('what must not happen twice is never sent twice', () async {
    server.dying = 1;
    await expectLater(
        server.client().post<String>('/auth/register', data: {'email': 'a'}),
        throwsA(isA<DioException>()));
    expect(server.ports, hasLength(1));
  });
}
