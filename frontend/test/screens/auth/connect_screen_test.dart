import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/config/api_config.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/screens/auth/connect_screen.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/utils/server_link.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _AuthService implements AuthService {
  var signedOut = 0;

  @override
  Future<void> clearLocalSession() async => signedOut++;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  late _AuthService auth;
  late AppDatabase db;
  late String at;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ApiConfig.setRuntimeBaseUrl('https://old.example.org');
    auth = _AuthService();
    db = AppDatabase(DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
  });
  tearDown(() => ApiConfig.setRuntimeBaseUrl(null));

  Future<void> show(
    WidgetTester tester,
    Widget page, {
    bool answers = true,
    bool signedIn = false,
    bool guest = false,
    Locale locale = const Locale('en'),
    double textScale = 1,
    ThemeMode mode = ThemeMode.light,
  }) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Widget other(BuildContext _, GoRouterState state) {
      at = state.uri.toString();
      return const SizedBox();
    }

    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => page),
      for (final p in ['/home', '/welcome', '/join/:code'])
        GoRoute(path: p, builder: other),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => auth),
        authStateProvider.overrideWith((ref) => signedIn),
        isGuestProvider.overrideWith((ref) => guest),
        serverProbeProvider.overrideWithValue((url) async => answers),
        appDatabaseProvider.overrideWithValue(db),
        outboxCoordinatorProvider
            .overrideWith((ref) async => throw StateError('offline')),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        locale: locale,
        theme: MitlistTheme.light,
        darkTheme: MitlistTheme.dark,
        themeMode: mode,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  const link =
      ServerLink(server: 'https://lists.example.org', invite: 'ABCD-1234');

  testWidgets('names both servers, and moves only after a yes', (tester) async {
    await show(tester, const ConnectScreen(link: link), signedIn: true);
    expect(find.text('Use lists.example.org?'), findsOneWidget);
    expect(find.textContaining('instead of old.example.org'), findsOneWidget);
    expect(
        find.textContaining('signed out of old.example.org'), findsOneWidget);
    expect(ApiConfig.baseUrl, 'https://old.example.org');
    expect(auth.signedOut, 0);

    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(auth.signedOut, 1);
    expect(ApiConfig.baseUrl, 'https://lists.example.org');
    final prefs = await SharedPreferences.getInstance();
    expect(
        prefs.getString(ApiConfig.serverUrlKey), 'https://lists.example.org');
    expect(at, '/join/ABCD-1234');
  });

  testWidgets('a change not sent yet keeps the old server', (tester) async {
    await db.enqueueOutbox(id: 'op', type: 'createItem', payload: const {});
    await show(tester, const ConnectScreen(link: link), signedIn: true);
    await tester.tap(find.text('Connect'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('haven’t synced yet'), findsOneWidget);
    expect(ApiConfig.baseUrl, 'https://old.example.org');
    expect(auth.signedOut, 0);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('not now changes nothing', (tester) async {
    await show(tester, const ConnectScreen(link: link), signedIn: true);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(ApiConfig.baseUrl, 'https://old.example.org');
    expect(auth.signedOut, 0);
    expect(at, '/home');
  });

  testWidgets('a guest is told what they lose', (tester) async {
    await show(tester, const ConnectScreen(link: link),
        signedIn: true, guest: true);
    expect(find.textContaining('without an account'), findsOneWidget);
  });

  testWidgets('a server that does not answer keeps the old one',
      (tester) async {
    await show(tester, const ConnectScreen(link: link), answers: false);
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No mitlist server answered'), findsOneWidget);
    expect(ApiConfig.baseUrl, 'https://old.example.org');
  });

  testWidgets('a server without https says where to open it', (tester) async {
    await show(
        tester,
        const ConnectScreen(
            link: ServerLink(server: 'http://192.168.1.20:8080')));
    expect(
        find.textContaining('Open http://192.168.1.20:8080'), findsOneWidget);
    expect(find.text('Connect'), findsNothing);
  });

  testWidgets('the code for the phone leads back to this server',
      (tester) async {
    await show(
        tester,
        const PhoneAppScreen(
            origin: 'https://lists.example.org', onPhone: false));
    expect(find.byType(QrImageView), findsOneWidget);
    expect(readServerLink('https://lists.example.org/connect')!.server,
        'https://lists.example.org');

    await show(
        tester,
        const PhoneAppScreen(
            origin: 'https://lists.example.org', onPhone: true));
    expect(find.text('Open in mitlist'), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
  });

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('fits at 360 wide with large text: $locale', (tester) async {
      await show(tester, const ConnectScreen(link: link),
          signedIn: true, guest: true, locale: locale, textScale: 2);
      expect(tester.takeException(), isNull);
      await show(
          tester,
          const PhoneAppScreen(
              origin: 'http://192.168.1.20:8080', onPhone: false),
          locale: locale,
          textScale: 2,
          mode: ThemeMode.dark);
      expect(tester.takeException(), isNull);
    });
  }
}
