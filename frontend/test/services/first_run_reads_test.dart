// A device in its very first run holds no saved answer, so its first requests
// go out without first asking the database for one (a browser has to fetch
// and create that database, and the first screen waited for it), and what the
// first screen needs from the server is asked beside the session question.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/response_cache_interceptor.dart';
import 'package:mitlist/services/token_store.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/utils/saved_answers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/memory_db.dart';

/// The database's own store, counting how often it is asked.
class _Asked implements ResponseCacheStore {
  _Asked(AppDatabase db) : _store = DriftResponseCacheStore(db);
  final DriftResponseCacheStore _store;
  int reads = 0;

  @override
  Future<CachedResponseBody?> read(String key) {
    reads++;
    return _store.read(key);
  }

  @override
  Future<void> write(String key, int statusCode, String bodyJson,
          {String? etag}) =>
      _store.write(key, statusCode, bodyJson, etag: etag);
}

class _Server implements HttpClientAdapter {
  bool down = false;
  final asked = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    asked.add('${options.method} ${options.uri.path}');
    if (down) {
      throw DioException.connectionError(
          requestOptions: options, reason: 'offline');
    }
    return ResponseBody.fromString(jsonEncode({'guest_start': true}), 200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
          'etag': ['"one"'],
        });
  }

  @override
  void close({bool force = false}) {}
}

class _NoTokens implements TokenStore {
  @override
  Future<String?> getAccessToken() async => null;
  @override
  Future<String?> getRefreshToken() async => null;
  @override
  Future<void> save(
      {required String accessToken, required String refreshToken}) async {}
  @override
  Future<void> clear() async {}
}

Future<SharedPreferences> _settings(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

void main() {
  late AppDatabase db;
  late _Server server;
  late _Asked store;

  setUp(() {
    db = memoryDb();
    server = _Server();
    store = _Asked(db);
  });
  tearDown(() async {
    SavedAnswers.forget();
    await db.close();
  });

  Dio client() => Dio(BaseOptions(baseUrl: 'https://home.example/api/v1'))
    ..httpClientAdapter = server
    ..interceptors.add(ResponseCacheInterceptor(store: () => store));

  Future<void> written() =>
      Future<void>.delayed(const Duration(milliseconds: 20));

  test('a first run asks the server without asking the database first',
      () async {
    SavedAnswers.startFrom(await _settings({}));
    expect(SavedAnswers.none, isTrue);
    final dio = client();

    await dio.get<Object?>('/oauth/providers');
    expect(store.reads, 0, reason: 'nothing was ever saved here');
    expect(server.asked, ['GET /api/v1/oauth/providers']);

    // Its answer is saved, and from then on the device is asked as always.
    await written();
    expect(SavedAnswers.none, isFalse);
    await dio.get<Object?>('/oauth/providers');
    expect(store.reads, 1);

    // The next run starts with a setting, so it is no first run.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), isNotEmpty);
    SavedAnswers.startFrom(prefs);
    expect(SavedAnswers.none, isFalse);
  });

  test('a first run that cannot reach the server still looks for a copy',
      () async {
    await store.write('GET https://home.example/api/v1/oauth/providers', 200,
        jsonEncode({'guest_start': true}));
    SavedAnswers.startFrom(await _settings({}));
    server.down = true;

    final answer = await client().get<Object?>('/oauth/providers');
    expect(answer.extra[ResponseCacheInterceptor.fromCacheExtra], isTrue);
    expect(store.reads, 1, reason: 'only after the request failed');
  });

  test('a run that starts with any setting reads as before', () async {
    SavedAnswers.startFrom(await _settings({'theme': 'dark'}));
    expect(SavedAnswers.none, isFalse);

    await client().get<Object?>('/oauth/providers');
    expect(store.reads, 1);
  });

  group('what the server offers is asked beside the session question', () {
    Future<bool> asksAtStart(Map<String, Object> settings) async {
      final prefs = await _settings(settings);
      var asked = false;
      final container = ProviderContainer(overrides: [
        authServiceProviderAsync.overrideWith(
            (ref) async => AuthService.forTest(client(), prefs, _NoTokens())),
        serverProvidersAnswerProvider.overrideWith((ref) async {
          asked = true;
          return null;
        }),
      ]);
      addTearDown(container.dispose);
      expect(await container.read(authBootstrapProvider.future), isFalse);
      return asked;
    }

    test('on a device nobody was signed in on', () async {
      expect(await asksAtStart({}), isTrue);
    });

    test('not where someone was: that start reads it with the rest', () async {
      expect(
          await asksAtStart(
              {AuthService.localDataOwnerKey: 'https://home.example user'}),
          isFalse);
    });
  });
}
