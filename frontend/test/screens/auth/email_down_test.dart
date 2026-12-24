import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/screens/auth/login_screen.dart';
import 'package:mitlist/screens/auth/signup_screen.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/sheets/save_account_sheet.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/email_delay_note.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_network.dart';

/// What the server answers while its email provider refuses, for any
/// address (backend: api.EmailDownError).
Exception _emailDown() {
  final request = RequestOptions(path: '/auth/register');
  return apiException(DioException(
    requestOptions: request,
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: request,
      statusCode: 503,
      data: <String, dynamic>{
        'error': 'email_unavailable',
        'message': 'email cannot be sent right now',
        'reason': 'right_now',
      },
    ),
  ));
}

class _Auth implements AuthService {
  _Auth({this.refuses = false});

  bool refuses;

  @override
  Future<RegistrationResult> register(RegisterRequest request,
      {bool rememberMe = true}) async {
    if (refuses) throw _emailDown();
    return const RegistrationResult(verificationRequired: true);
  }

  @override
  Future<void> requestPasswordReset(String email) async {
    if (refuses) throw _emailDown();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// The server had email for weeks of "we sent you a code" that nobody got
/// (2026-11-10 on). These hold what the screens say meanwhile.
void main() {
  late Map<String, dynamic> offers;
  final en = lookupAppLocalizations(const Locale('en'));

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    offers = {
      'google': true,
      'apple': true,
      'password': true,
      'password_reset': true,
      'guest': false,
      'email': true,
    };
  });

  Future<void> show(WidgetTester tester, Widget screen, AuthService auth,
      {Locale locale = const Locale('en'), double textScale = 1}) async {
    await tester.binding.setSurfaceSize(const Size(360, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final net = FakeNetwork(routes: {
      'GET /oauth/providers': (_) => FakeReply.ok(offers),
    });
    final dio = Dio(BaseOptions(baseUrl: 'https://home.example'))
      ..httpClientAdapter = net;
    final router = GoRouter(initialLocation: '/here', routes: [
      GoRoute(path: '/here', builder: (_, __) => screen),
      GoRoute(
          path: '/login', name: 'login', builder: (_, __) => const SizedBox()),
      GoRoute(
          path: '/signup',
          name: 'signup',
          builder: (_, __) => const SizedBox()),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        dioProvider.overrideWithValue(dio),
        authServiceProviderAsync.overrideWith((ref) async => auth),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        theme: MitlistTheme.light,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ));
    await _settle(tester);
  }

  testWidgets('sign-up says so before anything is typed, and offers the rest',
      (tester) async {
    offers['email_down'] = true;
    await show(tester, const SignupScreen(), _Auth());
    expect(find.text(en.authEmailDownOthers), findsOneWidget);
    expect(find.text(en.authLoginGoogle), findsOneWidget);
    expect(find.text(en.authLoginApple), findsOneWidget);
    expect(find.text(en.authSignupWithEmailButton), findsNothing);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('with nothing else to offer it only asks for patience',
      (tester) async {
    offers = {'password': true, 'email': true, 'email_down': true};
    await show(tester, const SignupScreen(), _Auth());
    expect(find.text(en.authEmailDown), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('a form already filled in stays when the server refuses it',
      (tester) async {
    await show(tester, const SignupScreen(), _Auth(refuses: true));
    await tester.tap(find.text(en.authSignupWithEmailButton));
    await _settle(tester);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Ada');
    await tester.enterText(fields.at(1), 'ada@example.com');
    await tester.enterText(fields.at(2), 'Correct-horse-9');
    await tester.pump();
    await tester.ensureVisible(find.text(en.authSignupCreateAccount));
    await tester.tap(find.text(en.authSignupCreateAccount));
    await _settle(tester);
    expect(find.text(en.authEmailDownOthers), findsOneWidget);
    expect(find.text('ada@example.com'), findsOneWidget);
    expect(find.text(en.authVerifyCodeLabel), findsNothing);
  });

  testWidgets('waiting for a code, a late one is said to be late',
      (tester) async {
    await show(tester, const SignupScreen(), _Auth());
    await tester.tap(find.text(en.authSignupWithEmailButton));
    await _settle(tester);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Ada');
    await tester.enterText(fields.at(1), 'ada@example.com');
    await tester.enterText(fields.at(2), 'Correct-horse-9');
    await tester.pump();
    await tester.ensureVisible(find.text(en.authSignupCreateAccount));
    await tester.tap(find.text(en.authSignupCreateAccount));
    await _settle(tester);
    expect(find.text(en.authEmailDelayed), findsNothing);
    offers['email_down'] = true;
    await tester.pump(EmailDelayNote.askEvery);
    await _settle(tester);
    expect(find.text(en.authEmailDelayed), findsOneWidget);
    offers.remove('email_down');
    await tester.pump(EmailDelayNote.askEvery);
    await _settle(tester);
    expect(find.text(en.authEmailDelayed), findsNothing);
  });

  testWidgets('a forgotten password: said in the sheet, no false promise',
      (tester) async {
    await show(tester, const LoginScreen(), _Auth(refuses: true));
    await tester.tap(find.text(en.authLoginWithEmailButton));
    await _settle(tester);
    await tester.ensureVisible(find.text(en.authLoginForgotPassword));
    await tester.tap(find.text(en.authLoginForgotPassword));
    await _settle(tester);
    expect(find.text(en.authEmailDownOthers), findsNothing);
    await tester.enterText(
        find
            .descendant(
                of: find.byType(BottomSheet), matching: find.byType(TextField))
            .first,
        'ada@example.com');
    await tester.tap(find.text(en.authLoginSendResetCode));
    await _settle(tester);
    expect(find.text(en.authEmailDownOthers), findsOneWidget);
    expect(find.text(en.authLoginResetCodeSent), findsNothing);
    expect(find.text(en.authLoginResetUnavailable), findsNothing);
  });

  testWidgets('saving a guest account offers Google and Apple meanwhile',
      (tester) async {
    offers['email_down'] = true;
    await show(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showSaveAccountSheet(context, householdName: 'Home'),
          child: const Text('open'),
        ),
      ),
      _Auth(),
    );
    await tester.tap(find.text('open'));
    await _settle(tester);
    expect(find.text(en.authEmailDownOthers), findsOneWidget);
    expect(find.text(en.accountUpgradeWithEmail), findsNothing);
    expect(find.text(en.authLoginGoogle), findsOneWidget);
  });

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('fits a small phone with large text: $locale', (tester) async {
      offers['email_down'] = true;
      await show(tester, const SignupScreen(), _Auth(),
          locale: locale, textScale: 2);
      expect(tester.takeException(), isNull);
      expect(find.text(lookupAppLocalizations(locale).authEmailDownOthers),
          findsOneWidget);
    });
  }

  test('an older app reads the refusal as a server that needs a moment', () {
    // What it knew: a 503 of ours is no verdict on what was typed.
    final e = _emailDown() as ApiException;
    expect(e.cause!.response!.statusCode, 503);
    expect(e.isEmailUnavailable, isTrue);
    expect(e.isEmailDown, isTrue);
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}
