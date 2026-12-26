import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/screens/auth/handover_screen.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/memory_db.dart';

User _user(String id, String name, {bool guest = false}) => User(
      id: id,
      email: guest ? '' : '$id@example.org',
      firstName: name,
      lastName: '',
      isActive: true,
      isVerified: !guest,
      isGuest: guest,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

class _Auth implements AuthService {
  _Auth({this.here});

  User? here;
  var gone = false;
  var offline = false;
  final calls = <String>[];

  void _answer() {
    if (offline) {
      final options = RequestOptions(path: '/auth/handover/look');
      throw ApiException('offline',
          cause: DioException.connectionError(
              requestOptions: options, reason: 'offline'));
    }
    if (gone) throw const ApiException('gone', code: 'not_found');
  }

  @override
  Future<HandoverView> lookAtHandover(String code) async {
    calls.add('look $code');
    _answer();
    return const HandoverView(
        userId: 'sam',
        name: 'Sam',
        isGuest: true,
        households: ['Home', 'Beach house']);
  }

  @override
  Future<User> getMe() async => here!;

  @override
  Future<void> logout() async {
    calls.add('out');
    here = null;
  }

  @override
  Future<TokenPair> takeHandover(String code, {bool rememberMe = true}) async {
    calls.add('take $code');
    _answer();
    return TokenPair(
        accessToken: 'a',
        refreshToken: 'r',
        user: here = _user('sam', 'Sam', guest: true));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  late AppDatabase db;
  late String at;
  late ProviderContainer container;

  setUp(() {
    SharedPreferences.setMockInitialValues({'last_shell_tab': 3});
    db = memoryDb();
    addTearDown(db.close);
  });

  Future<void> show(WidgetTester tester, _Auth auth) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    at = '/';
    final router = GoRouter(routes: [
      GoRoute(
          path: '/',
          builder: (_, __) => const HandoverScreen(code: 'K7PM-3XQD')),
      for (final p in ['/home', '/welcome'])
        GoRoute(
            path: p,
            builder: (_, state) {
              at = state.uri.toString();
              return const SizedBox();
            }),
    ]);
    addTearDown(router.dispose);
    container = ProviderContainer(overrides: [
      authServiceProviderAsync.overrideWith((ref) async => auth),
      authStateProvider.overrideWith((ref) => auth.here != null),
      isGuestProvider.overrideWith((ref) => auth.here?.isGuest ?? false),
      appDatabaseProvider.overrideWithValue(db),
      outboxCoordinatorProvider
          .overrideWith((ref) async => throw StateError('offline')),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        theme: MitlistTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('the link says whose it is and signs nobody in by itself',
      (tester) async {
    final auth = _Auth();
    await show(tester, auth);
    expect(find.text('Go on as Sam?'), findsOneWidget);
    expect(find.textContaining('With Home, Beach house'), findsOneWidget);
    expect(find.textContaining('Not Sam?'), findsOneWidget);
    expect(auth.calls, ['look K7PM-3XQD']);
    expect(container.read(authStateProvider), isFalse);

    await tester.tap(find.text('Go on as Sam'));
    await tester.pumpAndSettle();
    expect(auth.calls.last, 'take K7PM-3XQD');
    expect(container.read(authStateProvider), isTrue);
    expect(container.read(isGuestProvider), isTrue);
    expect(at, '/home');
  });

  testWidgets('a used or old code says how to get a new one', (tester) async {
    await show(tester, _Auth()..gone = true);
    expect(find.text('This code no longer works'), findsOneWidget);
    expect(find.textContaining('“mitlist on another device”'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(at, '/welcome');
  });

  testWidgets('without a connection it can be tried again', (tester) async {
    final auth = _Auth()..offline = true;
    await show(tester, auth);
    expect(find.text('This code no longer works'), findsNothing);
    auth.offline = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Go on as Sam?'), findsOneWidget);
  });

  testWidgets('someone else\'s account here is named before it is signed out',
      (tester) async {
    final auth = _Auth(here: _user('alex', 'Alex'));
    await show(tester, auth);
    expect(find.textContaining('Alex is signed in here now'), findsOneWidget);
    await tester.tap(find.text('Go on as Sam'));
    await tester.pumpAndSettle();
    // Looked at again first, so nobody is signed out for a dead code.
    expect(auth.calls,
        ['look K7PM-3XQD', 'look K7PM-3XQD', 'out', 'take K7PM-3XQD']);
    expect(at, '/home');
  });

  testWidgets('a change of theirs not sent yet keeps them signed in',
      (tester) async {
    await db.enqueueOutbox(id: 'op', type: 'createItem', payload: const {});
    final auth = _Auth(here: _user('alex', 'Alex'));
    await show(tester, auth);
    await tester.tap(find.text('Go on as Sam'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('haven’t synced yet'), findsOneWidget);
    expect(auth.calls, ['look K7PM-3XQD']);
    expect(container.read(authStateProvider), isTrue);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('a code that died meanwhile signs nobody out', (tester) async {
    final auth = _Auth(here: _user('alex', 'Alex'));
    await show(tester, auth);
    auth.gone = true;
    await tester.tap(find.text('Go on as Sam'));
    await tester.pumpAndSettle();
    expect(auth.calls, isNot(contains('out')));
    expect(find.text('This code no longer works'), findsOneWidget);
  });

  testWidgets('the same person is told so', (tester) async {
    final auth = _Auth(here: _user('sam', 'Sam', guest: true));
    await show(tester, auth);
    expect(find.text('You are Sam here already.'), findsOneWidget);
    await tester.tap(find.text('Open mitlist'));
    await tester.pumpAndSettle();
    expect(auth.calls, ['look K7PM-3XQD']);
    expect(at, '/home');
  });

  testWidgets('a guest with a list of their own hears that it goes',
      (tester) async {
    final auth = _Auth(here: _user('otter', 'Happy', guest: true));
    await show(tester, auth);
    expect(find.textContaining('The list you started'), findsNothing);

    await db.into(db.listItemsTable).insert(ListItemsTableCompanion.insert(
          id: 'milk',
          listId: 'groceries',
          name: 'Milk',
          quantity: 1,
          unit: '',
          checked: false,
          position: 0,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ));
    await show(tester, _Auth(here: _user('otter', 'Happy', guest: true)));
    expect(find.textContaining('The list you started'), findsOneWidget);
  });
}
