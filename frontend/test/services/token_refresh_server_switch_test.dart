import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/config/api_config.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/services/token_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<(HttpServer, List<String>)> _server(
    void Function(HttpRequest) handle) async {
  final hits = <String>[];
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    hits.add('${request.method} ${request.uri.path}');
    handle(request);
    await request.response.close();
  });
  return (server, hits);
}

void main() {
  tearDown(() => ApiConfig.setRuntimeBaseUrl(null));

  test(
      'after switching server in the login sheet, an expired session is '
      'refreshed by the server it belongs to', () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});

    final (oldServer, oldHits) = await _server((request) {
      request.response.statusCode = 401;
    });
    final (newServer, newHits) = await _server((request) {
      request.response.headers.contentType = ContentType.json;
      if (request.uri.path.endsWith('/auth/token/refresh')) {
        request.response.write(
            jsonEncode({'access_token': 'fresh', 'refresh_token': 'r2'}));
        return;
      }
      if (request.headers.value('authorization') != 'Bearer fresh') {
        request.response.statusCode = 401;
        return;
      }
      request.response.write('{"ok":true}');
    });
    addTearDown(() async {
      await oldServer.close(force: true);
      await newServer.close(force: true);
    });

    // The app launches against the default server and builds its client.
    ApiConfig.setRuntimeBaseUrl('http://127.0.0.1:${oldServer.port}');
    createApiClient();

    // The login sheet switches to a self-hosted server (a new client) and the
    // person signs in there. Later the access token expires.
    ApiConfig.setRuntimeBaseUrl('http://127.0.0.1:${newServer.port}');
    await SecureTokenStore.shared
        .save(accessToken: 'expired', refreshToken: 'r1');
    final dio = createApiClient();

    Object? answer;
    try {
      answer = (await dio.get<dynamic>('/lists')).data;
    } on DioException catch (e) {
      answer = 'HTTP ${e.response?.statusCode}';
    }

    expect(answer, {'ok': true});
    expect(oldHits, isEmpty);
    expect(newHits, contains('POST /api/v1/auth/token/refresh'));
    expect(await SecureTokenStore.shared.getRefreshToken(), 'r2');
  });
}
