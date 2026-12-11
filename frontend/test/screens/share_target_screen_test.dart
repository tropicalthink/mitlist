import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/recipe_import_queue_provider.dart';
import 'package:mitlist/screens/share_target_screen.dart';
import 'package:mitlist/services/recipe_import_queue.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The share target as Android opens it: `mitlist:///share-target?text=…`,
/// with the import screen it hands recipe links to.
Future<void> _pumpShared(
  WidgetTester tester,
  String text, {
  RecipeImportQueue? queue,
}) async {
  tester.view.physicalSize = const Size(1290, 2796);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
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
        path: '/recipes',
        builder: (context, state) => const Text('Recipes list'),
      ),
      GoRoute(
        path: '/recipes/create',
        builder: (context, state) => Text(
          'import ${state.uri.queryParameters['url'] ?? (state.extra as Map?)?['importText']}',
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (queue != null)
          recipeImportQueueProvider.overrideWith((ref) async => queue),
      ],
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

    test('every link in the text, each once', () {
      final shared = SharedText.parse(
        'Soups\nhttps://a.example/1\nhttps://b.example/2.\nhttps://a.example/1',
      );
      expect(shared.isLink, isFalse);
      expect(shared.urls, ['https://a.example/1', 'https://b.example/2']);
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

  testWidgets('a shared recipe written out opens the import screen with it',
      (tester) async {
    const caption = 'Fluffy pancakes\n200 g flour\n2 eggs\n300 ml milk\n'
        'Whisk together and fry in a hot pan.';
    await _pumpShared(tester, caption);

    await tester.tap(find.text('Recipes'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('import $caption'), findsOneWidget);
  });

  testWidgets('several shared links each queue for import', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final created = <String>[];
    final queue = RecipeImportQueue(
      prefs: await SharedPreferences.getInstance(),
      userId: 'user-1',
      clip: (url) async => throw StateError('not in this test'),
      create: (request) async => created.add(request.sourceUrl),
      savedRecipes: () async => const [],
      isKnownOffline: () => true,
    );
    addTearDown(queue.dispose);
    await _pumpShared(
      tester,
      'Soups to try\nhttps://a.example/1\nhttps://b.example/2',
      queue: queue,
    );

    await tester.tap(find.text('Recipes'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Recipes list'), findsOneWidget);
    expect(
      queue.jobs.map((j) => j.url),
      ['https://a.example/1', 'https://b.example/2'],
    );
    expect(created, isEmpty, reason: 'offline: nothing imports yet');
  });
}
