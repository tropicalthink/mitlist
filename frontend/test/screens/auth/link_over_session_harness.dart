// Shared by the reset and verify link tests: an emailed link for another
// account (bob), opened while alice is signed in, signs bob in. Nothing the
// app holds for alice may still be on screen afterwards. One test per file:
// the shared token store keeps futures from a test's fake-async zone.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/config/api_config.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/repositories/group_repository.dart';
import 'package:mitlist/services/api_client.dart' show dioProvider;
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/token_store.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

Group _group(String id, String name) => Group(
      id: id,
      name: name,
      currency: 'EUR',
      memberCount: 2,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

class _GroupService implements GroupService {
  _GroupService(this.groups);
  final List<Group> groups;

  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async =>
      List.of(groups);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

String _jwt(String userId) {
  String part(Map<String, Object?> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  return '${part({'alg': 'HS256'})}.${part({'sub': userId})}.sig';
}

/// Signs in alice by password; the emailed codes belong to bob.
class _Server implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.path;
    final String? user = path.endsWith('/auth/login')
        ? 'alice'
        : path.endsWith('/auth/password-reset/confirm') ||
                path.endsWith('/auth/verify-email')
            ? 'bob'
            : null;
    if (user == null) {
      throw DioException.connectionError(
          requestOptions: options, reason: 'offline');
    }
    return ResponseBody.fromString(
      jsonEncode({'access_token': _jwt(user), 'refresh_token': 'r-$user'}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Alice is signed in with her household on screen; the server now answers
/// for whoever holds the session, which after the link is bob.
Future<(ProviderContainer, AppDatabase)> aliceSignedIn() async {
  final db = AppDatabase(drift.DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  ));
  final dio =
      Dio(BaseOptions(baseUrl: '${ApiConfig.baseUrl}${ApiConfig.apiPrefix}'))
        ..httpClientAdapter = _Server();
  final container = ProviderContainer(overrides: [
    appDatabaseProvider.overrideWithValue(db),
    dioProvider.overrideWithValue(dio),
    groupRepositoryProvider.overrideWith((ref) async => GroupRepository(
          db: db,
          groups: _GroupService([_group('gB', "Bob's house")]),
        )),
  ]);
  final auth = await container.read(authServiceProviderAsync.future);
  await auth
      .login(const LoginRequest(email: 'alice@example.com', password: 'pw'));
  await GroupRepository(
    db: db,
    groups: _GroupService([_group('gA', "Alice's flat")]),
  ).refreshGroups();
  container.read(authStateProvider.notifier).state = true;
  container.listen(cachedGroupsProvider, (_, __) {});
  return (container, db);
}

Future<List<String>> householdsOnScreen(
    WidgetTester tester, ProviderContainer container) async {
  final groups =
      await tester.runAsync(() => container.read(cachedGroupsProvider.future));
  return groups!.map((g) => g.id).toList();
}

/// Lets the screen's request, its success pause and what follows run out.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 400));
  }
}

Future<void> pumpScreen(
    WidgetTester tester, ProviderContainer container, Widget screen) async {
  await tester.binding.setSurfaceSize(const Size(1200, 1800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: screen,
    ),
  ));
  await tester.pump();
}

void resetSharedSession() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await SecureTokenStore.shared.clear();
  });
}
