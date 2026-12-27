import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/screens/you/handover_code_screen.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/scan_code.dart';

class _Auth implements AuthService {
  var made = 0;
  var taken = false;
  var signedOutOthers = 0;
  var lasts = const Duration(minutes: 10);

  @override
  User? get cachedMe => User(
        id: 'sam',
        email: '',
        firstName: 'Sam',
        lastName: '',
        isActive: true,
        isVerified: false,
        isGuest: true,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );

  @override
  Future<({String code, DateTime until})> openHandover() async => (
        code: ['K7PM-3XQD', 'W4RT-8HNC'][made++ % 2],
        until: DateTime.now().add(lasts),
      );

  @override
  Future<bool> handoverTaken(String code) async => taken;

  @override
  Future<void> signOutOthers() async => signedOutOthers++;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  Future<_Auth> show(WidgetTester tester, HandoverFrom from,
      {_Auth? auth}) async {
    auth ??= _Auth();
    await tester.binding.setSurfaceSize(const Size(360, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => auth!),
        serverProvidersAnswerProvider.overrideWith(
            (ref) async => {'web_app_url': 'https://lists.example.org'}),
      ],
      child: MaterialApp(
        theme: MitlistTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: HandoverCodeScreen(from: from),
      ),
    ));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    return auth;
  }

  testWidgets('in a phone browser the app is one tap away', (tester) async {
    await show(tester, HandoverFrom.phoneBrowser);
    expect(find.text('Get the app'), findsOneWidget);
    expect(find.text('Open the app as Sam'), findsOneWidget);
    expect(find.text('K7PM-3XQD'), findsOneWidget);
    expect(find.byType(ScanCode), findsNothing);
  });

  testWidgets('a computer shows the code to scan', (tester) async {
    await show(tester, HandoverFrom.computerBrowser);
    expect(tester.widget<ScanCode>(find.byType(ScanCode)).data,
        'https://lists.example.org/join/K7PM-3XQD');
    expect(find.text('Get the app'), findsNothing);
  });

  testWidgets('the app says where to type it', (tester) async {
    await show(tester, HandoverFrom.app);
    expect(find.textContaining('open lists.example.org, choose “Sign in”'),
        findsOneWidget);
    expect(
        find.textContaining('“Code from your other device”'), findsOneWidget);
  });

  testWidgets('it says when the code was used, and what to do about it',
      (tester) async {
    final auth = await show(tester, HandoverFrom.app);
    auth.taken = true;
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('You are Sam on your other device too.'), findsOneWidget);
    expect(find.text('K7PM-3XQD'), findsNothing);

    await tester.tap(find.text('Sign out everywhere else'));
    await tester.pumpAndSettle();
    expect(find.textContaining('This one stays signed in'), findsOneWidget);
    expect(auth.signedOutOthers, 0);
    await tester.tap(find.text('Sign out everywhere else').last);
    await tester.pump(const Duration(milliseconds: 500));
    expect(auth.signedOutOthers, 1);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a code that ran out gives way to a new one', (tester) async {
    final auth = _Auth()..lasts = Duration.zero;
    await show(tester, HandoverFrom.app, auth: auth);
    expect(find.text('This code has run out.'), findsOneWidget);
    auth.lasts = const Duration(minutes: 10);
    await tester.tap(find.text('New code'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('W4RT-8HNC'), findsOneWidget);
  });

  testWidgets('back from the store, a nearly spent code is replaced',
      (tester) async {
    final auth = _Auth()..lasts = const Duration(minutes: 1);
    await show(tester, HandoverFrom.phoneBrowser, auth: auth);
    auth.lasts = const Duration(minutes: 10);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('W4RT-8HNC'), findsOneWidget);
  });
}
