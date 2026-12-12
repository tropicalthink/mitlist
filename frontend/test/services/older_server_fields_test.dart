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
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/services/api_client.dart' show dioProvider;
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A self-hosted v1.0.5 server: it decodes bodies with
/// DisallowUnknownFields, so a field it does not know fails the whole
/// request with a 400 "invalid request body". Keeps every body it accepted.
class _V105Server implements HttpClientAdapter {
  static const _fields = {
    '/auth/register': {'email', 'password', 'first_name', 'last_name'},
    '/groups': {'name', 'description', 'currency'},
    '/auth/me': {
      'first_name',
      'last_name',
      'avatar_url',
      'tips_emails_enabled',
      'language',
    },
  };

  final accepted = <String, List<Map<String, dynamic>>>{};

  static ResponseBody _json(Object body, int status) => ResponseBody.fromString(
        jsonEncode(body),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.path;
    final known = _fields[path];
    if (known == null) {
      throw DioException.connectionError(
          requestOptions: options, reason: 'offline');
    }
    final body = Map<String, dynamic>.from(options.data as Map);
    if (!known.containsAll(body.keys)) {
      return _json(
          {'error': 'validation_error', 'message': 'invalid request body'},
          400);
    }
    // v1.0.5 required a last name on PATCH /auth/me.
    if (path == '/auth/me' && body['last_name'] == '') {
      return _json({
        'error': 'validation_error',
        'message': 'validation error on last_name: last_name is required',
        'field': 'last_name',
      }, 400);
    }
    accepted.putIfAbsent(path, () => []).add(body);
    const stamp = '2026-01-01T00:00:00Z';
    return switch (path) {
      '/auth/register' => _json({'verification_required': true}, 201),
      '/groups' => _json({
          'id': '11111111-1111-1111-1111-111111111111',
          'name': body['name'],
          'currency': body['currency'],
          'created_at': stamp,
          'updated_at': stamp,
        }, 201),
      _ => _json({
          'id': 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
          'email': 'alice@example.com',
          'first_name': 'Alice',
          'last_name': 'A',
          'is_active': true,
          'is_verified': true,
          'is_guest': false,
          'language': body['language'],
          'created_at': stamp,
          'updated_at': stamp,
        }, 200),
    };
  }

  @override
  void close({bool force = false}) {}
}

Future<(ProviderContainer, _V105Server)> _app() async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  final server = _V105Server();
  final db = AppDatabase(drift.DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  ));
  addTearDown(db.close);
  final container = ProviderContainer(overrides: [
    appDatabaseProvider.overrideWithValue(db),
    dioProvider.overrideWithValue(
        Dio(BaseOptions(baseUrl: '${ApiConfig.baseUrl}${ApiConfig.apiPrefix}'))
          ..httpClientAdapter = server),
  ]);
  addTearDown(container.dispose);
  return (container, server);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The latest self-hosted release lets anyone sign up, so the invite a
  // person came with is not needed there; refusing the sign-up over it locked
  // invited people out.
  test('an invited sign-up goes through on a v1.0.5 server', () async {
    final (container, server) = await _app();
    final auth = await container.read(authServiceProviderAsync.future);

    final result = await auth.register(const RegisterRequest(
      email: 'alice@example.com',
      password: 'correct horse',
      firstName: 'Alice',
      lastName: 'A',
      inviteCode: 'SUNNY-OTTER-ABC',
    ));

    expect(result.verificationRequired, isTrue);
    expect(server.accepted['/auth/register'], [
      {
        'email': 'alice@example.com',
        'password': 'correct horse',
        'first_name': 'Alice',
        'last_name': 'A',
      },
    ]);
  });

  test('a household can be created on a v1.0.5 server', () async {
    final (container, server) = await _app();
    final groups = await container.read(groupServiceProviderAsync.future);

    final group = await groups.createGroup(const CreateGroupRequest(
      name: 'Flat',
      currency: 'EUR',
      timeZone: 'Europe/Berlin',
    ));

    expect(group.name, 'Flat');
    expect(server.accepted['/groups'], [
      {'name': 'Flat', 'description': null, 'currency': 'EUR'},
    ]);
  });

  // The app reports its language with the device's zone; a server without
  // household zones still needs the language, or its emails stay English.
  test('the language report reaches a v1.0.5 server', () async {
    final (container, server) = await _app();
    final auth = await container.read(authServiceProviderAsync.future);

    final me = await auth.updateMe(const UpdateUserRequest(
      language: 'de',
      timeZone: 'Europe/Berlin',
    ));

    expect(me.language, 'de');
    expect(server.accepted['/auth/me'], [
      {'language': 'de'},
    ]);
  });

  // A one-word name sends an empty last name, which a v1.0.5 server refuses;
  // the first name still reaches it.
  test('a one-word name reaches a v1.0.5 server', () async {
    final (container, server) = await _app();
    final auth = await container.read(authServiceProviderAsync.future);

    await auth
        .updateMe(const UpdateUserRequest(firstName: 'Sam', lastName: ''));

    expect(server.accepted['/auth/me'], [
      {'first_name': 'Sam'},
    ]);
  });
}
