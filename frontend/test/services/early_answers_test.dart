import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/early_answers.dart';
import 'package:mitlist/services/response_cache_interceptor.dart';

class _Kept implements ResponseCacheStore {
  final kept = <String, String>{};

  @override
  Future<CachedResponseBody?> read(String key) async => null;

  @override
  Future<void> write(String key, int statusCode, String bodyJson,
      {String? etag}) async {
    kept[key] = bodyJson;
  }
}

class _Server implements HttpClientAdapter {
  final asked = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    asked.add(options.path);
    return ResponseBody.fromString('{"guest":false}', 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Server server;
  late _Kept kept;
  Map<String, dynamic>? told;

  Dio client() => Dio(BaseOptions(baseUrl: 'https://home.example/api/v1'))
    ..httpClientAdapter = server
    ..interceptors.add(EarlyAnswerInterceptor(() async {
      final once = told;
      told = null;
      return once;
    }))
    ..interceptors.add(ResponseCacheInterceptor(store: () => kept));

  setUp(() {
    server = _Server();
    kept = _Kept();
  });

  test('what the page heard is the first answer, and kept like any other',
      () async {
    told = {'guest_start': true};
    final dio = client();
    final first = await dio.get('/oauth/providers');
    expect(first.data, {'guest_start': true});
    expect(server.asked, isEmpty);
    expect(kept.kept, {
      'GET https://home.example/api/v1/oauth/providers': '{"guest_start":true}',
    });

    final second = await dio.get('/oauth/providers');
    expect(second.data, {'guest': false});
    expect(server.asked, ['/oauth/providers']);
  });

  test('every other question goes to the server', () async {
    told = {'guest_start': true};
    await client().get('/groups');
    expect(server.asked, ['/groups']);
    expect(told, isNotNull);
  });

  test('outside a browser nothing was asked early', () async {
    expect(await EarlyAnswers.signedOut(), isFalse);
    expect(await EarlyAnswers.providers(), isNull);
  });
}
