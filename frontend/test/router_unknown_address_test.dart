import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/router.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('an address with no page says so in the app\'s language',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(overrides: [
      authBootstrapProvider.overrideWith((ref) async => true),
      authStateProvider.overrideWith((ref) => true),
    ]);
    addTearDown(container.dispose);
    final router = container.read(routerProvider);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        locale: const Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ));
    router.go('/nonsense/page');
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Diese Seite gibt es nicht'), findsOneWidget);
    expect(find.textContaining('GoException'), findsNothing);
  });

  test('a page the app dropped but sent emails link to is no dead end', () {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(overrides: [
      authBootstrapProvider.overrideWith((ref) async => false),
    ]);
    addTearDown(container.dispose);
    final match = container
        .read(routerProvider)
        .configuration
        .findMatch(Uri.parse('/you/shopping-locations'));
    expect(match.isError, isFalse);
  });
}
