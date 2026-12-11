import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/screens/share_target_screen.dart';

/// The share target as Android opens it: `mitlist:///share-target?text=…`,
/// with the import screen it hands recipe links to.
Future<void> _pumpShared(WidgetTester tester, String text) async {
  final router = GoRouter(
    initialLocation:
        Uri(path: '/share-target', queryParameters: {'text': text}).toString(),
    routes: [
      GoRoute(
        path: '/share-target',
        builder: (context, state) => ShareTargetScreen(
          initialText: state.uri.queryParameters['text'],
        ),
      ),
      GoRoute(
        path: '/recipes/create',
        builder: (context, state) =>
            Text('import ${state.uri.queryParameters['url']}'),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('SharedText', () {
    test('a link with the page title a browser shares is a link', () {
      final shared = SharedText.parse(
        'Red lentil soup\nhttps://example.com/soup?ref=share&lang=en',
      );
      expect(shared.isLink, isTrue);
      expect(shared.title, 'Red lentil soup');
      expect(shared.url, 'https://example.com/soup?ref=share&lang=en');
    });

    test('a bare link is a link named after its site', () {
      final shared = SharedText.parse('  https://www.example.com/soup  ');
      expect(shared.isLink, isTrue);
      expect(shared.title, 'www.example.com');
    });

    test('punctuation after a link in a sentence is not part of it', () {
      final shared =
          SharedText.parse('Try this one: https://example.com/soup.');
      expect(shared.url, 'https://example.com/soup');
    });

    test('a list with a link in it is not a link', () {
      final shared = SharedText.parse('Groceries\nMilk\nhttps://example.com');
      expect(shared.isLink, isFalse);
      expect(shared.lines, ['Milk']);
    });

    test('text without a link is not a link', () {
      expect(SharedText.parse('Milk\nEggs').isLink, isFalse);
      expect(SharedText.parse('Milk').url, isNull);
    });
  });

  testWidgets('a shared recipe link opens the import screen with that link',
      (tester) async {
    const link = 'https://example.com/soup?ref=share&lang=en';
    await _pumpShared(tester, 'Red lentil soup\n$link');

    expect(find.text('Red lentil soup\n$link'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('import $link'), findsOneWidget);
  });

  testWidgets('shared text without a link waits for a destination',
      (tester) async {
    await _pumpShared(tester, 'Milk\nEggs');

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.byType(ShareTargetScreen), findsOneWidget);
    expect(find.textContaining('import'), findsNothing);
  });
}
