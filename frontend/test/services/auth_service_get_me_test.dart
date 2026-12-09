import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/token_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers `GET /auth/me` and counts how often it was asked.
class _MeAdapter implements HttpClientAdapter {
  int meRequests = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    if (options.path.endsWith('/auth/me') && options.method == 'GET') {
      meRequests++;
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return ResponseBody.fromString(
      jsonEncode({
        'id': 'u1',
        'email': 'a@example.com',
        'first_name': 'Ada',
        'last_name': 'L',
        'is_active': true,
        'is_verified': true,
        'is_guest': false,
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      }),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _NoTokens implements TokenStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  // A cold start asked for the profile from the session bootstrap, Home, and
  // again on the first Chores and Money visits: four requests for one answer.
  test('the profile is fetched once for everyone who asks at a cold start',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final adapter = _MeAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost'))
      ..httpClientAdapter = adapter;
    final auth = AuthService.forTest(dio, prefs, _NoTokens());

    final concurrent = await Future.wait([auth.getMe(), auth.getMe()]);
    final later = await auth.getMe();

    expect([
      for (final u in [...concurrent, later]) u.id
    ], [
      'u1',
      'u1',
      'u1'
    ]);
    expect(adapter.meRequests, 1);
    expect(auth.cachedMe?.id, 'u1');
  });
}
