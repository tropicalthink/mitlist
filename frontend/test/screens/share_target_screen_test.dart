import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/recipe_import_queue_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/screens/share_target_screen.dart';
import 'package:mitlist/services/recipe_import_queue.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The share target as Android opens it: `mitlist:///share-target?text=…`,
/// with the import screen it hands recipe links to.
Future<GoRouter> _pumpShared(
  WidgetTester tester,
  String text, {
  RecipeImportQueue? queue,
  ListRepository? lists,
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
      GoRoute(path: '/home', builder: (_, __) => const Text('HOME')),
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
        if (lists != null) ...[
          listRepositoryProvider.overrideWith((ref) async => lists),
          cachedGroupsProvider.overrideWith((ref) async => [
                Group(
                  id: 'g1',
                  name: 'Home',
                  createdAt: DateTime.utc(2026),
                  updatedAt: DateTime.utc(2026),
                )
              ]),
        ],
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

class _Lists implements ListRepository {
  String? name;
  final items = <String>[];

  @override
  Future<ItemList> createListOfflineFirst(CreateListRequest req) async {
    name = req.name;
    return ItemList(
      id: 'l1',
      groupId: req.groupId,
      name: req.name,
      type: 'shopping',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
  }

  @override
  Future<ListItem> createItemOfflineFirst(
      String listId, CreateListItemRequest req,
      {bool deferImmediateSync = false, String? addedBy}) async {
    items.add(req.name);
    return ListItem(
      id: '${items.length}',
      listId: listId,
      name: req.name,
      quantity: 1,
      unit: '',
      checked: false,
      position: 0,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
  }

  @override
  void triggerAutoSync() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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

  // The first line named the list, so the first thing to buy was not on it.
  for (final (text, name, items) in [
    (
      'Oat milk\nBananas\nRice',
      'Shared items',
      ['Oat milk', 'Bananas', 'Rice']
    ),
    ('Oat milk', 'Shared items', ['Oat milk']),
    ('For Sunday:\nBananas\nRice', 'For Sunday', ['Bananas', 'Rice']),
    ('For Sunday\n\nBananas\nRice', 'For Sunday', ['Bananas', 'Rice']),
  ]) {
    testWidgets('a shared list keeps every line ($text)', (tester) async {
      final lists = _Lists();
      await _pumpShared(tester, text, lists: lists);
      await tester.tap(find.text('Lists'));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(lists.name, name);
      expect(lists.items, items);
      await tester.pump(const Duration(seconds: 10));
    });
  }

  // The second share kept showing the first one's text.
  testWidgets('sharing again while the screen is open shows the new text',
      (tester) async {
    final router = await _pumpShared(tester, 'Milk\nEggs');
    router.go(Uri(path: '/share-target', queryParameters: {'text': 'Rice'})
        .toString());
    await tester.pumpAndSettle();
    expect(find.text('Rice'), findsOneWidget);
    expect(find.text('Milk\nEggs'), findsNothing);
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
