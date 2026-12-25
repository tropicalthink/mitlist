// What the app asks at one moment is one request, and every read in it still
// behaves as one of its own (contracts/live, "reads").

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/config/api_config.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/services/gathered_reads.dart';
import 'package:mitlist/services/response_cache_interceptor.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/memory_db.dart';

typedef _Handler = FutureOr<ResponseBody> Function(
    RequestOptions options, String body);

class _Server implements HttpClientAdapter {
  _Handler answer = (options, body) => json({'path': options.uri.path});
  final asked = <String>[];

  static ResponseBody json(Object? body, [int status = 200]) =>
      ResponseBody.fromString(jsonEncode(body), status, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });

  /// POST /reads as our server answers it, [bodies] by path.
  static ResponseBody reads(String body, Map<String, Object> bodies) => json({
        'answers': [
          for (final read in (jsonDecode(body) as Map)['reads'] as List)
            if (bodies[(read as Map)['path']] case final Object found)
              if (read['etag'] == 'm-${jsonEncode(found)}')
                {'status': 304, 'etag': read['etag']}
              else
                {
                  'status': 200,
                  'etag': 'm-${jsonEncode(found)}',
                  'body': found,
                }
            else
              {
                'status': 404,
                'body': {'error': 'not found'}
              },
        ],
      });

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final body = requestStream == null
        ? ''
        : utf8
            .decode([for (final part in await requestStream.toList()) ...part]);
    asked.add('${options.method} ${options.uri}'
        .replaceFirst('https://home.example/api/v1', ''));
    return answer(options, body);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late AppDatabase db;
  late _Server server;
  late Dio dio;

  Dio client() {
    final dio = Dio(BaseOptions(
        baseUrl: 'https://home.example/api/v1',
        receiveTimeout: const Duration(seconds: 30)));
    dio.httpClientAdapter = GatheredReads(server,
        saved: db.getMarkedResponses,
        unchanged: (keys) => unawaited(db.touchResponses(keys)));
    dio.transformer = ReadBodyTransformer(dio.transformer);
    dio.interceptors
      ..add(ForeignAnswerInterceptor())
      ..add(ResponseCacheInterceptor(store: () => DriftResponseCacheStore(db)))
      ..add(InterceptorsWrapper(onRequest: (options, handler) {
        options.headers
            .putIfAbsent(ApiConfig.authorizationHeader, () => 'Bearer mine');
        handler.next(options);
      }));
    return dio;
  }

  setUp(() {
    db = memoryDb();
    server = _Server();
    dio = client();
  });
  tearDown(() => db.close());

  Future<List<Object?>> ask(List<String> paths) async {
    final answers = await Future.wait([
      for (final path in paths)
        dio.get<Object?>(path).then((r) => r.data, onError: (Object e) => e)
    ]);
    // What is kept is written beside the answer.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return answers;
  }

  const home = {
    'lists': ['Groceries', 'Käse 🧀']
  };
  const chores = [1, 2, 3];

  test('one request, and nothing sent again that has not changed', () async {
    var sent = 0;
    server.answer = (options, body) {
      final answer =
          _Server.reads(body, {'/home?group=1': home, '/chores': chores});
      return ResponseBody(answer.stream.map((bytes) {
        sent += bytes.length;
        return bytes;
      }), 200, headers: answer.headers);
    };
    expect(await ask(['/home?group=1', '/chores']), [home, chores]);
    expect(server.asked, ['POST /reads']);
    final first = sent;

    expect(await ask(['/home?group=1', '/chores']), [home, chores]);
    expect(server.asked, ['POST /reads', 'POST /reads']);
    expect(sent - first, lessThan(first));

    // Fresh, though the body was here: not marked as a saved copy.
    final again = await dio.get<Object?>('/chores');
    expect(again.statusCode, 200);
    expect(again.extra[ResponseCacheInterceptor.fromCacheExtra], isNull);
    expect(server.asked.last, 'POST /reads', reason: 'its mark goes along');
  });

  group('read ahead', () {
    setUp(() {
      GatheredReads.forgetAhead();
      server.answer = (options, body) => options.path.endsWith('/reads')
          ? _Server.reads(body, {'/home?group=1': home, '/chores': chores})
          : _Server.json(chores);
    });

    test('answers the first who asks, then the server is asked again',
        () async {
      await GatheredReads.ahead(() => ask(['/home?group=1', '/chores']));
      expect(server.asked, ['POST /reads']);

      expect(await ask(['/home?group=1', '/chores']), [home, chores]);
      expect(server.asked, ['POST /reads'], reason: 'read a moment ago');

      expect(await ask(['/home?group=1', '/chores']), [home, chores]);
      expect(server.asked, ['POST /reads', 'POST /reads']);
    });

    test('a change, ours or news of one, and it is asked', () async {
      await GatheredReads.ahead(() => ask(['/home?group=1', '/chores']));
      await dio.post<Object?>('/chores/1/complete');
      expect(await ask(['/chores']), [chores]);
      expect(server.asked,
          ['POST /reads', 'POST /chores/1/complete', 'POST /reads']);

      server.asked.clear();
      await GatheredReads.ahead(() => ask(['/home?group=1', '/chores']));
      GatheredReads.forgetAhead();
      expect(await ask(['/chores']), [chores]);
      expect(server.asked, ['POST /reads', 'POST /reads']);
    });

    test('what the server refused is asked again', () async {
      await GatheredReads.ahead(() => ask(['/chores', '/gone']));
      await ask(['/gone']);
      expect(server.asked, hasLength(2));
    });
  });

  test('a read alone with nothing kept is a plain request', () async {
    expect(await ask(['/home']), [
      {'path': '/api/v1/home'}
    ]);
    expect(server.asked, ['GET /home']);
  });

  test('a refusal is one read\'s own', () async {
    server.answer = (options, body) => _Server.reads(body, {'/home': home});
    final answers = await ask(['/home', '/recipes/gone']);
    expect(answers.first, home);
    final refused = answers.last as DioException;
    expect(refused.type, DioExceptionType.badResponse);
    expect(refused.response!.statusCode, 404);
    expect(refused.response!.data, {'error': 'not found'});
    expect(refused.requestOptions.path, '/recipes/gone');
  });

  test('what the server does not read together is asked on its own', () async {
    server.answer = (options, body) => options.method == 'GET'
        ? _Server.json(['alone'])
        : _Server.json({
            'answers': [
              {'status': 200, 'body': home},
              {'status': 404},
            ]
          });
    expect(await ask(['/home', '/elsewhere']), [
      home,
      ['alone']
    ]);
    expect(server.asked, ['POST /reads', 'GET /elsewhere']);
  });

  test('an older server is asked one by one, and tried once', () async {
    server.answer = (options, body) => options.method == 'POST'
        ? ResponseBody.fromString('404 page not found', 404)
        : _Server.json({'path': options.uri.path});
    final expected = [
      {'path': '/api/v1/home'},
      {'path': '/api/v1/chores'}
    ];
    expect(await ask(['/home', '/chores']), expected);
    expect(await ask(['/home', '/chores']), expected);
    expect(server.asked.where((r) => r == 'POST /reads'), hasLength(1));
    expect(server.asked, hasLength(5));
  });

  test('without a connection each falls back on its own copy', () async {
    server.answer = (options, body) => _Server.reads(body, {'/home': home});
    await ask(['/home', '/nothing']);
    server.answer = (options, body) => throw DioException.connectionError(
        requestOptions: options, reason: 'gone');
    final answers = await ask(['/home', '/nothing']);
    expect(answers.first, home);
    final failed = answers.last as DioException;
    expect(failed.type, DioExceptionType.connectionError);
    expect(failed.requestOptions.path, '/nothing');
  });

  test('a sign-in page of the network is nobody\'s answer', () async {
    server.answer =
        (options, body) => ResponseBody.fromString('<html>', 200, headers: {
              Headers.contentTypeHeader: ['text/html']
            });
    for (final answer in await ask(['/home', '/chores'])) {
      expect((answer as DioException).error, isA<NotOurServer>());
    }
    expect(server.asked, ['POST /reads']);
  });

  test('one that is less patient gives up alone', () async {
    final slow = Completer<void>();
    server.answer = (options, body) async {
      await slow.future;
      return _Server.reads(body, {'/home': home, '/chores': chores});
    };
    final patient = dio.get<Object?>('/home');
    final other = dio.get<Object?>('/chores',
        options: Options(receiveTimeout: const Duration(milliseconds: 30)));
    await expectLater(
        other,
        throwsA(isA<DioException>()
            .having((e) => e.type, 'type', DioExceptionType.receiveTimeout)));
    slow.complete();
    expect((await patient).data, home);
  });

  test('two people\'s reads never go together', () async {
    server.answer = (options, body) => _Server.json(
        [options.headers[ApiConfig.authorizationHeader], options.uri.path]);
    final mine = dio.get<Object?>('/home');
    final theirs = dio.get<Object?>('/chores',
        options:
            Options(headers: {ApiConfig.authorizationHeader: 'Bearer theirs'}));
    expect((await mine).data, ['Bearer mine', '/api/v1/home']);
    expect((await theirs).data, ['Bearer theirs', '/api/v1/chores']);
  });

  test('reads the answers a running server gives', () async {
    final contract =
        jsonDecode(File('../contracts/live/lists_v1.json').readAsStringSync())
            as Map<String, dynamic>;
    server.answer = (options, body) => options.method == 'POST'
        ? _Server.json(contract['reads'])
        : _Server.json({'error': 'not found'}, 404);
    final answers = await ask(['/lists/1', '/lists/2']);
    final body = (contract['reads'] as Map)['answers'][0]['body'];
    expect(answers.first, body);
    expect((answers.last as DioException).response?.statusCode, 404);
    server.answer = (options, body) {
      expect(jsonDecode(body)['reads'][0]['etag'],
          (contract['reads'] as Map)['answers'][0]['etag']);
      return _Server.json(contract['reads_unchanged']);
    };
    expect((await ask(['/lists/1'])).single, body);
  });
}
