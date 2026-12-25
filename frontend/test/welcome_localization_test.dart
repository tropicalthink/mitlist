import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/screens/auth/welcome_screen.dart';

Widget _buildApp({required Locale locale}) {
  final router = GoRouter(
    initialLocation: '/welcome',
    routes: [
      GoRoute(
        path: '/welcome',
        name: 'welcome',
        builder: (context, state) => const WelcomeScreen(),
      ),
    ],
  );

  return ProviderScope(
    // A server without guest_start (D-79): the account-first welcome.
    overrides: [serverProvidersAnswerProvider.overrideWith((ref) async => {})],
    child: MaterialApp.router(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    ),
  );
}

void main() {
  group('WelcomeScreen localization', () {
    testWidgets('renders English tagline', (tester) async {
      await tester.pumpWidget(_buildApp(locale: const Locale('en')));
      await tester.pumpAndSettle();

      expect(find.text('The trick to living together.'), findsOneWidget);
      // Solid and outline buttons are uppercased.
      expect(find.text('Get started'), findsOneWidget);
      expect(find.text('I have an account'), findsOneWidget);
      // This server makes no guests: no guest door.
      expect(find.text('Continue as guest'), findsNothing);
    });

    testWidgets('renders German tagline and buttons', (tester) async {
      await tester.pumpWidget(_buildApp(locale: const Locale('de')));
      await tester.pumpAndSettle();

      expect(find.text('Der Trick fürs Zusammenleben.'), findsOneWidget);
      expect(find.text('Loslegen'), findsOneWidget);
      expect(find.text('Ich habe ein Konto'), findsOneWidget);
    });
  });
}
