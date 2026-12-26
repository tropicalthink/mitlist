import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/config/api_config.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/repositories/group_repository.dart';
import 'package:mitlist/services/api_client.dart' show dioProvider;
import 'package:mitlist/services/api_error_mapper.dart' show ApiException;
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/first_home.dart' show ColdStartLines;
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/response_cache_interceptor.dart';
import 'package:mitlist/services/token_store.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Local data (cached households, queued writes, cached HTTP answers) belongs
/// to the account that wrote it. Whatever way a session ends, the next account
/// to sign in on the device must see none of it and send none of it.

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

/// An access token shaped like the server's: a JWT whose subject is the user.
String _jwt(String userId) {
  String part(Map<String, Object?> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  return '${part({'alg': 'HS256'})}.${part({'sub': userId})}.sig';
}

/// The API, answering a sign-in for `<user>@example.com` with a session for
/// that user.
class _Server implements HttpClientAdapter {
  /// Whose session the browser's refresh cookie holds; null: none.
  static String? cookieOwner;

  /// The answer to a refresh comes once the test says so; null: at once.
  static Completer<void>? refreshAnswer;

  /// How long the last refresh would wait for its answer.
  static Duration? refreshPatience;

  /// The body of every request, by path.
  static final Map<String, Object?> sent = {};

  /// The answer to making a guest comes once the test says so.
  static Completer<void> guestAnswer = Completer();

  /// Every password reset confirmation's body, in order.
  static final List<Map<dynamic, dynamic>> resets = [];

  /// Answers as a server from before the reset took Remember me: a field it
  /// does not know is an invalid body.
  static bool refusesRememberMe = false;

  /// The request whose answer gets lost, once; [takes] says whether the
  /// server did what it asked. After that, only a new sign-in is known.
  static String? losesAnswerTo;
  static bool takes = true;
  static bool sessionEnded = false;
  static final List<String> paths = [];

  /// Whether a sign-out reaches it, and takes the cookie away.
  static bool takesSignOut = false;

  static ResponseBody _session(String userId, {String? claim}) =>
      ResponseBody.fromString(
        jsonEncode({
          'access_token': _jwt(userId),
          'refresh_token': '',
          if (claim != null) 'claim': claim,
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    sent[options.path] = options.data;
    paths.add(options.path);
    if (options.path == losesAnswerTo) {
      losesAnswerTo = null;
      sessionEnded = takes;
      throw DioException.connectionError(
          requestOptions: options, reason: 'lost');
    }
    const guest = {
      'id': 'guest',
      'email': 'g@example.com',
      'first_name': 'G',
      'last_name': '',
      'is_active': true,
      'is_verified': false,
      'is_guest': true,
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-01-01T00:00:00Z',
    };
    final handover = switch (options.path) {
      '/auth/handover/take' => {
          'access_token': _jwt('guest'),
          'refresh_token': '',
          'user': guest,
        },
      '/auth/handover/taken' => {
          'taken': (options.data as Map)['code'] == 'USED-CODE',
        },
      '/auth/sign-out-others' => <String, Object?>{},
      _ => null,
    };
    if (handover != null) {
      return ResponseBody.fromString(jsonEncode(handover), 200, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });
    }
    if (options.path == '/auth/me' && options.method == 'GET') {
      return ResponseBody.fromString(
        jsonEncode(guest),
        sessionEnded ? 401 : 200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (options.path.endsWith('/auth/token/refresh')) {
      refreshPatience = options.receiveTimeout;
      await refreshAnswer?.future;
    }
    final owner = cookieOwner;
    if (options.path.endsWith('/auth/token/refresh') && owner != null) {
      return _session(owner);
    }
    if (options.path.endsWith('/auth/logout') && takesSignOut) {
      cookieOwner = null;
      return ResponseBody.fromString('', 204);
    }
    if (options.path.endsWith('/auth/verify-email') ||
        options.path.endsWith('/oauth/handoff/exchange')) {
      return _session('alice');
    }
    if (options.path.endsWith('/auth/password-reset/confirm')) {
      final body = options.data as Map;
      resets.add(body);
      if (refusesRememberMe && body.containsKey('remember_me')) {
        return ResponseBody.fromString(
          jsonEncode({
            'error': 'validation_error',
            'message': 'invalid request body',
          }),
          400,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }
      return _session('alice');
    }
    if (options.path.endsWith('/auth/guest')) {
      await guestAnswer.future;
      return _session('guest');
    }
    if (options.path.endsWith('/auth/guest/convert')) {
      return _session('guest', claim: 'claim-1');
    }
    if (options.path.endsWith('/auth/change-password')) {
      return ResponseBody.fromString(
        jsonEncode({'access_token': _jwt('alice'), 'refresh_token': 'r2'}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (options.path.endsWith('/auth/login')) {
      final email = (options.data as Map)['email'] as String;
      final userId = email.split('@').first;
      return ResponseBody.fromString(
        jsonEncode({
          'access_token': _jwt(userId),
          'refresh_token': 'refresh-$userId',
        }),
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

/// Never reaches a server: every request fails as if the device is offline.
class _Offline implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    throw DioException.connectionError(
        requestOptions: options, reason: 'offline');
  }

  @override
  void close({bool force = false}) {}
}

AppDatabase _memoryDb() => AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));

String get _apiBase => '${ApiConfig.baseUrl}${ApiConfig.apiPrefix}';

/// One run of the app against [db] (the on-disk database survives restarts).
Future<AuthService> _launch(AppDatabase db) async {
  final dio = Dio(BaseOptions(baseUrl: _apiBase))
    ..httpClientAdapter = _Server();
  final container = ProviderContainer(overrides: [
    appDatabaseProvider.overrideWithValue(db),
    dioProvider.overrideWithValue(dio),
  ]);
  addTearDown(container.dispose);
  return container.read(authServiceProviderAsync.future);
}

Future<void> _signIn(AuthService auth, String userId,
        {bool rememberMe = true}) =>
    auth.login(
      LoginRequest(email: '$userId@example.com', password: 'pw'),
      rememberMe: rememberMe,
    );

/// What the household screens show [userId]'s session: the cached list,
/// else what the server says (only [serverGroups]).
Future<List<String>> _householdsShown(
        AppDatabase db, List<Group> serverGroups) async =>
    (await GroupRepository(db: db, groups: _GroupService(serverGroups))
            .loadGroups())
        .map((g) => g.id)
        .toList();

/// An offline `GET /groups`, answered from the HTTP response cache if at all.
Future<Object?> _offlineGroupsAnswer(AppDatabase db) async {
  final dio = Dio(BaseOptions(baseUrl: _apiBase))
    ..httpClientAdapter = _Offline();
  dio.interceptors.add(
    ResponseCacheInterceptor(store: () => DriftResponseCacheStore(db)),
  );
  try {
    return (await dio.get<dynamic>('/groups')).data;
  } on DioException catch (e) {
    return e.type;
  }
}

/// A's session leaves behind: a cached household, a queued write and a
/// cached HTTP answer.
Future<void> _useAppAsA(AppDatabase db) async {
  await GroupRepository(
    db: db,
    groups: _GroupService([_group('gA', "A's flat")]),
  ).refreshGroups();
  await db.enqueueOutbox(
    id: 'op-a',
    type: 'createListItem',
    payload: {'list_id': 'list-a', 'name': 'milk'},
  );
  await db.upsertResponseCache(
    cacheKey: ResponseCacheInterceptor.cacheKey(
        RequestOptions(baseUrl: _apiBase, path: '/groups')),
    statusCode: 200,
    bodyJson: jsonEncode([
      {'id': 'gA', 'name': "A's flat"}
    ]),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await SecureTokenStore.shared.clear();
  });

  tearDown(() => ApiConfig.setRuntimeBaseUrl(null));

  test(
      'a session the server refused, with a write still queued: '
      'the next account sees none of it and sends none of it', () async {
    final db = _memoryDb();
    addTearDown(db.close);
    final auth = await _launch(db);

    await _signIn(auth, 'alice');
    await _useAppAsA(db);
    // The server refuses the refresh token: the refresh interceptor ends the
    // session locally.
    await auth.clearLocalSession();

    await _signIn(auth, 'bob');

    expect(await _householdsShown(db, [_group('gB', "B's house")]), ['gB']);
    expect(await db.outboxCount(), 0,
        reason: "A's queued write must not drain under B's token");
    expect(await _offlineGroupsAnswer(db), DioExceptionType.connectionError,
        reason: "B offline must not be served A's cached answer");
  });

  test(
      'a guest answered after someone signed in to their own account does not '
      'take over: their session and queued writes stay', () async {
    final db = _memoryDb();
    addTearDown(db.close);
    final auth = await _launch(db);
    _Server.guestAnswer = Completer();
    // The cold start asks for a guest; meanwhile Sign in goes through.
    final guest = auth.createGuest();
    final refused = expectLater(guest, throwsA(isA<SessionSuperseded>()));
    await _signIn(auth, 'alice');
    await _useAppAsA(db);
    _Server.guestAnswer.complete();
    await refused;

    expect(await auth.getAccessToken(), _jwt('alice'));
    expect(auth.localDataOwner, endsWith(' alice'));
    expect(await db.outboxCount(), 1);
  });

  test(
      'lines typed before signing in go with the sign-out: the next account '
      'gets none of them', () async {
    final db = _memoryDb();
    addTearDown(db.close);
    final auth = await _launch(db);
    await ColdStartLines.write(['Oat milk']);
    await _signIn(auth, 'alice');
    await auth.logout();
    expect(await ColdStartLines.readFor('bob'), isEmpty);
  });

  test('a scan left in the middle of its check goes with the sign-out',
      () async {
    final db = _memoryDb();
    addTearDown(db.close);
    final auth = await _launch(db);
    await _signIn(auth, 'alice');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('scan_unfinished:alice', '{}');
    await auth.logout();
    expect(prefs.containsKey('scan_unfinished:alice'), isFalse);
  });

  test(
      'a session that was not to be remembered: after a restart the next '
      'account sees none of it', () async {
    final db = _memoryDb();
    addTearDown(db.close);
    final first = await _launch(db);
    await _signIn(first, 'alice', rememberMe: false);
    await _useAppAsA(db);

    // The app process ends; a session not to be remembered lived only in
    // memory, so the next launch finds no token.
    await SecureTokenStore.shared.clear();
    final next = await _launch(db);
    expect(await next.bootstrapSession(), isFalse);

    await _signIn(next, 'bob');

    expect(await _householdsShown(db, [_group('gB', "B's house")]), ['gB']);
    expect(await db.outboxCount(), 0);
    expect(await _offlineGroupsAnswer(db), DioExceptionType.connectionError);
  });

  test(
      'switching server: an account on the new server sees nothing from the '
      'old one, even with the same user id', () async {
    final db = _memoryDb();
    addTearDown(db.close);
    final auth = await _launch(db);
    await _signIn(auth, 'alice');
    await _useAppAsA(db);

    // The login screen's server sheet.
    await auth.clearLocalSession();
    ApiConfig.setRuntimeBaseUrl('https://other.example.org');

    await _signIn(auth, 'alice');

    expect(await _householdsShown(db, [_group('gB', 'Elsewhere')]), ['gB']);
    expect(await db.outboxCount(), 0);
  });

  test(
      'the same person signing back in after a refused refresh keeps their '
      'cached households and queued writes', () async {
    final db = _memoryDb();
    addTearDown(db.close);
    final auth = await _launch(db);
    await _signIn(auth, 'alice');
    await _useAppAsA(db);
    await auth.clearLocalSession();

    await _signIn(auth, 'alice');

    expect(await _householdsShown(db, const []), ['gA']);
    expect(await db.outboxCount(), 1);
  });

  test(
      'a session signed in before local data had an owner keeps its queued '
      'writes when it saves new tokens', () async {
    // Signed in by an older build: tokens and data, no owner recorded.
    SharedPreferences.setMockInitialValues({'persist_session': true});
    FlutterSecureStorage.setMockInitialValues({
      'access_token': _jwt('alice'),
      'refresh_token': 'r1',
    });
    final db = _memoryDb();
    addTearDown(db.close);
    await _useAppAsA(db);

    final auth = await _launch(db);
    expect(await auth.bootstrapSession(), isTrue);
    await auth.changePassword(const ChangePasswordRequest(
        oldPassword: 'old', newPassword: 'Correct-horse-battery-9'));

    expect(await _householdsShown(db, const []), ['gA']);
    expect(await db.outboxCount(), 1);
  });

  group('on the web —', () {
    setUp(() => ApiConfig.debugIsWeb = true);
    tearDown(() {
      ApiConfig.debugIsWeb = null;
      _Server.cookieOwner = null;
      _Server.refreshAnswer = null;
      _Server.sent.clear();
      _Server.paths.clear();
      _Server.resets.clear();
      _Server.refusesRememberMe = false;
      _Server.takesSignOut = false;
    });

    test(
        'a sign-out the server never heard is finished before the cookie can '
        'sign the person back in', () async {
      SharedPreferences.setMockInitialValues({'persist_session': true});
      _Server.cookieOwner = 'alice';
      final db = _memoryDb();
      addTearDown(db.close);
      final auth = await _launch(db);
      expect(await auth.bootstrapSession(), isTrue);
      await auth.logout();

      expect(await (await _launch(db)).bootstrapSession(), isFalse,
          reason: 'the server cannot be told yet');
      _Server.takesSignOut = true;
      expect(await (await _launch(db)).bootstrapSession(), isFalse);
      expect(_Server.cookieOwner, isNull);

      // Nothing is left of it for whoever signs in next.
      _Server.cookieOwner = 'bob';
      expect(await (await _launch(db)).bootstrapSession(), isTrue);
      expect(_Server.cookieOwner, 'bob');
    });

    test(
        'Remember me is sent with a password reset, and a server from before '
        'it took the field still resets', () async {
      final db = _memoryDb();
      addTearDown(db.close);
      final auth = await _launch(db);

      await auth.confirmPasswordReset('12345678', 'New password 1!',
          rememberMe: true);
      expect(_Server.resets, [
        {
          'token': '12345678',
          'new_password': 'New password 1!',
          'remember_me': true,
        }
      ]);

      _Server.resets.clear();
      _Server.refusesRememberMe = true;
      final pair = await auth.confirmPasswordReset(
          '12345678', 'New password 1!',
          rememberMe: true);
      expect(pair.accessToken, isNotEmpty);
      expect(_Server.resets.last,
          {'token': '12345678', 'new_password': 'New password 1!'});
    });

    test(
        'a session restored from its cookie owns the data it finds and keeps '
        'its queued writes when it saves new tokens', () async {
      SharedPreferences.setMockInitialValues({'persist_session': true});
      _Server.cookieOwner = 'alice';
      final db = _memoryDb();
      addTearDown(db.close);
      await _useAppAsA(db);

      final auth = await _launch(db);
      expect(await auth.bootstrapSession(), isTrue);
      expect(auth.localDataOwner, endsWith(' alice'));
      await auth.changePassword(const ChangePasswordRequest(
          oldPassword: 'old', newPassword: 'Correct-horse-battery-9'));

      expect(await db.outboxCount(), 1);
    });

    test(
        'on a line that hangs, a browser that remembers someone opens on what '
        'it has, and takes the answer when it comes', () async {
      SharedPreferences.setMockInitialValues({'persist_session': true});
      _Server.cookieOwner = 'alice';
      final db = _memoryDb();
      addTearDown(db.close);
      await _useAppAsA(db);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          AuthService.localDataOwnerKey, '${ApiConfig.baseUrl} alice');
      await prefs.setString(
          ApiConfig.userDataKey,
          jsonEncode(User(
            id: 'alice',
            email: 'a@b.c',
            firstName: 'Alice',
            lastName: '',
            isActive: true,
            isVerified: true,
            isGuest: false,
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
          ).toJson()));

      final answer = _Server.refreshAnswer = Completer();
      final auth = await _launch(db);
      expect(auth.cachedMe, isNotNull);
      final watch = Stopwatch()..start();
      expect(await auth.bootstrapSession(), isTrue);
      expect(watch.elapsed, lessThan(const Duration(seconds: 4)));
      expect(await auth.getAccessToken(), isNull);
      expect(await db.outboxCount(), 1);

      answer.complete();
      await pumpEventQueue();
      expect(await auth.getAccessToken(), isNotNull);
      expect(await db.outboxCount(), 1);
    });

    test('a browser that knows nobody does not wait long to say so', () async {
      final db = _memoryDb();
      addTearDown(db.close);
      expect(await (await _launch(db)).bootstrapSession(), isFalse);
      expect(_Server.refreshPatience, AuthService.webVisitorPatience);
    });

    test(
        'a guest whose browser forgot everything but the cookie, on a slow '
        'line: no new guest takes their place', () async {
      final db = _memoryDb();
      addTearDown(db.close);
      final auth = await _launch(db);
      // The server did not answer in time, so the first screen came up.
      expect(await auth.bootstrapSession(), isFalse);

      // Still no answer: nobody new either.
      await expectLater(auth.createGuest(), throwsA(isA<ApiException>()));
      expect(_Server.paths, isNot(contains('/auth/guest')));

      _Server.cookieOwner = 'guest';
      final back = await auth.createGuest(firstName: 'Someone');
      expect(back.cameBack, isTrue);
      expect(back.user!.id, 'guest');
      expect(_Server.paths, isNot(contains('/auth/guest')));
      expect(await auth.isAuthenticated(), isTrue);
      expect(auth.localDataOwner, endsWith(' guest'));
    });

    test('the same guest, once the server answers, before they typed anything',
        () async {
      final db = _memoryDb();
      addTearDown(db.close);
      final auth = await _launch(db);
      expect(await auth.whoseBrowser(), isNull);
      expect(await auth.bootstrapSession(), isFalse);

      final someone = auth.whoseBrowser();
      _Server.cookieOwner = 'guest';
      expect((await someone)!.id, 'guest');
      expect((await auth.createGuest()).user!.id, 'guest');
      expect(_Server.paths, isNot(contains('/auth/guest')));

      // Signed out, and someone new: nobody of before.
      _Server.takesSignOut = true;
      await auth.logout();
      expect(await auth.whoseBrowser(), isNull);
      _Server.guestAnswer = Completer()..complete();
      expect((await auth.createGuest()).cameBack, isFalse);
    });

    test('a guest the server signed out is known by name until someone is here',
        () async {
      final db = _memoryDb();
      addTearDown(db.close);
      _Server.cookieOwner = 'guest';
      final auth = await _launch(db);
      expect(await auth.bootstrapSession(), isTrue);
      await auth.getMe();
      await auth.sessionRefused();
      expect(auth.lostGuestName, 'G');
      expect(auth.cachedMe, isNull);

      await _signIn(auth, 'alice');
      expect(auth.lostGuestName, isNull);
    });

    test('either side of a hand-over knows that this browser is not alone',
        () async {
      final db = _memoryDb();
      addTearDown(db.close);
      _Server.cookieOwner = 'guest';
      final auth = await _launch(db);
      expect(await auth.bootstrapSession(), isTrue);
      await auth.getMe();
      expect(await auth.handoverTaken('OPEN-CODE'), isFalse);
      expect(auth.isKnownElsewhere, isFalse);
      expect(await auth.handoverTaken('USED-CODE'), isTrue);
      expect(auth.isKnownElsewhere, isTrue);
      // The others signed out: only this one is left.
      await auth.signOutOthers();
      expect(auth.isKnownElsewhere, isFalse);

      await auth.takeHandover('K7PM-3XQD');
      expect(auth.isKnownElsewhere, isTrue);
      // Someone else here is not known elsewhere for it.
      await _signIn(auth, 'alice');
      expect(auth.isKnownElsewhere, isFalse);
    });

    test(
        'Remember me is sent with a code and an OAuth sign-in, not only a '
        'password', () async {
      final db = _memoryDb();
      addTearDown(db.close);
      final auth = await _launch(db);

      await auth.verifyEmail('12345678', claim: 'c', rememberMe: false);
      expect(
          (_Server.sent['/auth/verify-email'] as Map)['remember_me'], isFalse);
      await auth.exchangeOAuthHandoff('h', rememberMe: true);
      expect((_Server.sent['/oauth/handoff/exchange'] as Map)['remember_me'],
          isTrue);
    });
  });

  test('a guest conversion answers with the claim its code proves', () async {
    final db = _memoryDb();
    addTearDown(db.close);
    final auth = await _launch(db);

    final pair = await auth.convertGuest(const ConvertGuestRequest(
        email: 'g@example.com', password: 'pw', firstName: 'G', lastName: ''));

    expect(pair.claim, 'claim-1');
  });

  group('when the answer to a new password is lost', () {
    const convert = ConvertGuestRequest(
        email: 'g@example.com', password: 'pw', firstName: 'G', lastName: '');

    Future<AuthService> launch(String path, {required bool takes}) async {
      final db = _memoryDb();
      addTearDown(db.close);
      _Server.sessionEnded = false;
      final auth = await _launch(db);
      await auth.getMe();
      _Server.losesAnswerTo = path;
      _Server.takes = takes;
      _Server.paths.clear();
      return auth;
    }

    test('a guest who has become an account is signed in to it', () async {
      final auth = await launch('/auth/guest/convert', takes: true);
      final pair = await auth.convertGuest(convert);
      expect(pair.accessToken, _jwt('g'));
      expect(await auth.isAuthenticated(), isTrue);
    });

    test('one who has not is told, and may try again', () async {
      final auth = await launch('/auth/guest/convert', takes: false);
      await expectLater(
          auth.convertGuest(convert), throwsA(isA<ApiException>()));
      expect(_Server.paths, isNot(contains('/auth/login')),
          reason:
              'the address may be someone else, with a household of theirs');
      expect((await auth.convertGuest(convert)).claim, 'claim-1');
    });

    test('a changed password signs back in with the new one', () async {
      final auth = await launch('/auth/change-password', takes: true);
      await auth.changePassword(
          const ChangePasswordRequest(oldPassword: 'old', newPassword: 'new'));
      expect(_Server.sent['/auth/login'], containsPair('password', 'new'));
    });
  });
}
