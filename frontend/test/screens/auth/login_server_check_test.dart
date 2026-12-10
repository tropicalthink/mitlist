import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/config/api_config.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/screens/auth/login_screen.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/connectivity_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_network.dart';

class _AuthService implements AuthService {
  @override
  Future<void> clearLocalSession() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

// Plans/058 A2. The server picker accepted any answer at /healthz, so a
// captive portal or a mistyped address of any website "worked" and the app
// switched to it.
void main() {
  late FakeNetwork net;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    net = FakeNetwork(routes: {
      'GET /healthz': (_) => const FakeReply.text(200, 'ok'),
    });
  });
  tearDown(() => ApiConfig.setRuntimeBaseUrl(null));

  Future<void> pickServer(WidgetTester tester, String url) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final probe = Dio()..httpClientAdapter = net;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => _AuthService()),
        oauthProvidersProvider.overrideWith((ref) async => (
              google: false,
              apple: false,
              password: true,
              guest: false,
              passwordReset: true,
              signup: SignupMode.open,
            )),
        serverProbeProvider.overrideWithValue(
            (base) => ConnectivityService.probeServer(base, client: probe)),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const LoginScreen(),
      ),
    ));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.tap(find.text('Choose your server'));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.enterText(find.byType(TextField).last, url);
    await tester.tap(find.text('Use this server'));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  testWidgets('a captive portal\'s page is not a mitlist server',
      (tester) async {
    net.link = const CaptivePortal();

    await pickServer(tester, 'https://home.example');

    expect(find.text('No mitlist server answered at this address.'),
        findsOneWidget);
    expect(ApiConfig.runtimeBaseUrl, isNull);
  });

  testWidgets('a website that is not mitlist is refused', (tester) async {
    net.routes['GET /healthz'] = (_) => const FakeReply.text(
        200, '<html><body>Welcome</body></html>',
        contentType: 'text/html');

    await pickServer(tester, 'https://home.example');

    expect(find.text('No mitlist server answered at this address.'),
        findsOneWidget);
    expect(ApiConfig.runtimeBaseUrl, isNull);
  });

  testWidgets('a mitlist server saying ok is used', (tester) async {
    await pickServer(tester, 'https://home.example');

    expect(
        find.text('No mitlist server answered at this address.'), findsNothing);
    expect(ApiConfig.runtimeBaseUrl, 'https://home.example');
    expect(net.served.single.path, 'GET /healthz');
  });
}
