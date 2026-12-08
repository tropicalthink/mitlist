import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/config/api_config.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/services/api_client.dart' show dioProvider;
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers every login and keeps the bodies it was sent.
class _Server implements HttpClientAdapter {
  final logins = <Map<String, dynamic>>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    if (options.path.endsWith('/auth/login')) {
      logins.add(Map<String, dynamic>.from(options.data as Map));
      return ResponseBody.fromString(
        jsonEncode({'access_token': 'a', 'refresh_token': 'r'}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    throw DioException.connectionError(
        requestOptions: options, reason: 'offline');
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Remember me reaches the server only from the web, where the session lives
  // in a cookie the server sets. A phone keeps its own tokens, and a
  // self-hosted server older than the field rejects the whole body with a 400.
  test('a phone signs in with only the credentials an older server accepts',
      () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final server = _Server();
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    final container = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      dioProvider.overrideWithValue(Dio(
          BaseOptions(baseUrl: '${ApiConfig.baseUrl}${ApiConfig.apiPrefix}'))
        ..httpClientAdapter = server),
    ]);
    addTearDown(container.dispose);
    final auth = await container.read(authServiceProviderAsync.future);
    const credentials =
        LoginRequest(email: 'alice@example.com', password: 'pw');

    await auth.login(credentials, rememberMe: true);
    await auth.login(credentials, rememberMe: false);

    expect(server.logins, [
      {'email': 'alice@example.com', 'password': 'pw'},
      {'email': 'alice@example.com', 'password': 'pw'},
    ]);
  });
}
