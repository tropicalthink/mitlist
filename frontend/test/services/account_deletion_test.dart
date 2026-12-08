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
import 'package:mitlist/providers/home_widgets_provider.dart'
    show widgetBridgeProvider;
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/repositories/group_repository.dart';
import 'package:mitlist/services/api_client.dart' show dioProvider;
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/widgets/widget_bridge.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _GroupService implements GroupService {
  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async => [
        Group(
          id: 'gA',
          name: "Alice's flat",
          currency: 'EUR',
          memberCount: 2,
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 1),
        ),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

String _jwt(String userId) {
  String part(Map<String, Object?> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  return '${part({'alg': 'HS256'})}.${part({'sub': userId})}.sig';
}

/// Signs alice in and deletes her account.
class _Server implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    if (options.path.endsWith('/auth/login')) {
      return ResponseBody.fromString(
        jsonEncode({'access_token': _jwt('alice'), 'refresh_token': 'r'}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (options.method == 'DELETE' && options.path.endsWith('/auth/me')) {
      return ResponseBody.fromString('', 204);
    }
    throw DioException.connectionError(
        requestOptions: options, reason: 'offline');
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('deleting the account clears what signing out clears, widgets included',
      () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});

    // The native side of the home screen widgets.
    const channel = MethodChannel('test/widgets');
    final widgetCalls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      widgetCalls.add(call.method);
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    final container = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      dioProvider.overrideWithValue(Dio(
          BaseOptions(baseUrl: '${ApiConfig.baseUrl}${ApiConfig.apiPrefix}'))
        ..httpClientAdapter = _Server()),
      widgetBridgeProvider
          .overrideWithValue(WidgetBridge(channel: channel, isSupported: true)),
    ]);
    addTearDown(container.dispose);

    final auth = await container.read(authServiceProviderAsync.future);
    await auth
        .login(const LoginRequest(email: 'alice@example.com', password: 'pw'));
    final groups = GroupRepository(db: db, groups: _GroupService());
    await groups.refreshGroups();
    widgetCalls.clear();

    await auth.deleteMe();

    expect(await auth.getAccessToken(), isNull);
    expect(await groups.getGroupsOnce(), isEmpty,
        reason: "the deleted account's households stay on the device");
    expect(widgetCalls, contains('clearAll'),
        reason: 'home screen widgets keep showing the deleted account');
  });
}
