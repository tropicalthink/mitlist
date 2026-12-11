import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/recipe_import_queue_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/screens/recipes/recipe_creation_screen.dart';
import 'package:mitlist/services/recipe_import_queue.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _url = 'https://www.chefkoch.de/rezepte/123/linsensuppe.html';

/// The server's clip of [_url]: five ingredients, two steps.
const _clip = RecipeClipResponse(
  title: 'Linsensuppe',
  sourceUrl: _url,
  instructionsMd: 'Zwiebeln anschwitzen.\n\nLinsen zugeben und köcheln.',
  prepTimeMinutes: 10,
  cookTimeMinutes: 30,
  servings: '4',
  ingredients: [
    RecipeClipIngredient(rawText: '200 g rote Linsen'),
    RecipeClipIngredient(rawText: '1 Zwiebel'),
    RecipeClipIngredient(rawText: '1 l Gemüsebrühe'),
    RecipeClipIngredient(rawText: '1 EL Tomatenmark'),
    RecipeClipIngredient(rawText: 'Salz'),
  ],
  imageUrl: null,
  imageOptions: [],
  tags: [],
);

class _ClipRecipeService implements RecipeService {
  final List<String> clipped = [];

  /// The server is out of reach while set.
  bool offline = false;

  @override
  Future<RecipeClipResponse> clipRecipeFromUrl(String url) async {
    clipped.add(url);
    if (offline) {
      throw DioException(
        requestOptions: RequestOptions(path: '/recipes/clip'),
        type: DioExceptionType.connectionError,
      );
    }
    return _clip;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Future<void> _pumpCreation(
  WidgetTester tester,
  _ClipRecipeService service, {
  Locale locale = const Locale('en'),
  RecipeCreationScreen screen = const RecipeCreationScreen(startWithLink: true),
}) async {
  // A large phone: at 360 wide the German step header overflows (plan 061
  // reworks that layout).
  tester.view.physicalSize = const Size(1290, 2796);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        recipeServiceProviderAsync.overrideWith((ref) async => service),
        cachedGroupsProvider.overrideWith((ref) async => const <Group>[]),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: screen,
      ),
    ),
  );
  await tester.pump();
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the import toast counts in the reader\'s language',
      (tester) async {
    final service = _ClipRecipeService();
    await _pumpCreation(tester, service, locale: const Locale('de'));

    await tester.enterText(find.byType(TextField).first, _url);
    await tester.pump();
    await tester.ensureVisible(find.text('Details abrufen'));
    await tester.tap(find.text('Details abrufen'));
    await _settle(tester);

    expect(service.clipped, [_url]);
    expect(find.text('5 Zutaten und 2 Schritte importiert'), findsOneWidget);
    expect(find.textContaining('ingredient'), findsNothing);
  });

  testWidgets(
      'opened with a link, it imports that link once and fills the form',
      (tester) async {
    final service = _ClipRecipeService();
    await _pumpCreation(
      tester,
      service,
      screen: const RecipeCreationScreen(initialUrl: '  $_url\n'),
    );
    await _settle(tester);
    await tester.pump(const Duration(seconds: 4));

    expect(service.clipped, [_url]);
    expect(find.text('Linsensuppe', skipOffstage: false), findsOneWidget);
  });

  testWidgets('offline, a link waits in the queue and imports once online',
      (tester) async {
    tester.view.physicalSize = const Size(1290, 2796);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final service = _ClipRecipeService()..offline = true;
    final created = <CreateRecipeRequest>[];
    final queue = RecipeImportQueue(
      prefs: await SharedPreferences.getInstance(),
      userId: 'user-1',
      clip: service.clipRecipeFromUrl,
      create: (request) async => created.add(request),
      savedRecipes: () async => const [],
    );
    addTearDown(queue.dispose);
    final router = GoRouter(
      initialLocation:
          Uri(path: '/create', queryParameters: {'url': _url}).toString(),
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const Text('Recipes'),
          routes: [
            GoRoute(
              path: 'create',
              builder: (context, state) => RecipeCreationScreen(
                initialUrl: state.uri.queryParameters['url'],
              ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          recipeServiceProviderAsync.overrideWith((ref) async => service),
          cachedGroupsProvider.overrideWith((ref) async => const <Group>[]),
          recipeImportQueueProvider.overrideWith((ref) async => queue),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await _settle(tester);

    expect(find.text('Check your connection and try again.'), findsOneWidget);
    await tester.tap(find.text('Import when online'));
    await _settle(tester);

    expect(find.text('Recipes'), findsOneWidget, reason: 'the screen closed');
    expect(
      find.text("Link saved. The recipe imports when you're online."),
      findsOneWidget,
    );
    expect(queue.jobs.map((j) => j.url), [_url]);
    expect(created, isEmpty);

    service.offline = false;
    final run = await queue.run();

    expect(run.imported, 1);
    expect(created.single.title, 'Linsensuppe');
    expect(created.single.sourceUrl, _url);
    expect(created.single.groupId, isNull);
    expect(queue.jobs, isEmpty);
  });
}
