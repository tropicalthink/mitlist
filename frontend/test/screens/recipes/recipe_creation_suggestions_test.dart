import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show grocerySeedProvider;
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/recipes/recipe_creation_screen.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

// An imported recipe arrives with the tags the app worked out filled in, and
// a line when the library already holds it.

const _url = 'https://www.bbcgoodfood.com/recipes/easy-chicken-curry';

const _clip = RecipeClipResponse(
  title: 'Easy chicken curry',
  sourceUrl: _url,
  instructionsMd: 'Fry the onion.\n\nAdd the chicken and the paste.',
  prepTimeMinutes: 5,
  cookTimeMinutes: 20,
  totalTimeMinutes: 25,
  servings: '4',
  ingredients: [
    RecipeClipIngredient(rawText: '1 onion', name: 'onion'),
    RecipeClipIngredient(
        rawText: '500 g chicken thighs', name: 'chicken thighs'),
    RecipeClipIngredient(rawText: '2 tbsp curry paste', name: 'curry paste'),
  ],
  imageUrl: null,
  imageOptions: [],
  tags: [],
);

class _Service implements RecipeService {
  _Service({this.householdTags = const []});
  final List<String> householdTags;

  int clips = 0;

  @override
  Future<RecipeClipResponse> clipRecipeFromUrl(String url) async {
    clips++;
    return _clip;
  }

  @override
  Future<List<RecipeTagCount>> listRecipeTags({
    String? groupId,
    int limit = 30,
  }) async =>
      [for (final tag in householdTags) RecipeTagCount(tag: tag, count: 2)];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _Repo implements RecipeRepository {
  _Repo({this.saved});

  /// A recipe the library already holds under [_url].
  final Recipe? saved;
  CreateRecipeRequest? created;

  @override
  Future<Recipe?> findLikelyDuplicate({
    required String title,
    String sourceUrl = '',
    Iterable<String> ingredients = const [],
    String? groupId,
  }) async =>
      sourceUrl == _url ? saved : null;

  @override
  Future<Recipe> createRecipeOfflineFirst(CreateRecipeRequest req) async {
    created = req;
    return Recipe(
      id: 'new',
      title: req.title,
      description: '',
      prepTime: 0,
      cookTime: 0,
      servings: 1,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

final _l10n = lookupAppLocalizations(const Locale('en'));

Future<void> _pumpImported(
  WidgetTester tester, {
  required _Service service,
  required _Repo repo,
  Locale locale = const Locale('en'),
  Size size = const Size(1290, 2796),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: '/create',
    routes: [
      GoRoute(path: '/', builder: (_, __) => const Text('Recipes')),
      GoRoute(
        path: '/create',
        builder: (_, __) => const RecipeCreationScreen(startWithLink: true),
      ),
      GoRoute(
        path: '/recipes/:recipeId',
        name: 'recipeDetail',
        builder: (_, state) =>
            Text('Recipe ${state.pathParameters['recipeId']}'),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      recipeServiceProviderAsync.overrideWith((ref) async => service),
      recipeRepositoryProvider.overrideWith((ref) async => repo),
      cachedGroupsProvider.overrideWith((ref) async => const <Group>[]),
      grocerySeedProvider.overrideWith((ref) async {}),
    ],
    child: MaterialApp.router(
      locale: locale,
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  ));
  await tester.pump();
  await tester.enterText(find.byType(TextField).first, _url);
  await tester.pump();
  final fetch =
      find.text(lookupAppLocalizations(locale).recipeCreationFetchDetails);
  await tester.tap(fetch);
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _create(WidgetTester tester) async {
  // The import's toast sits over the button until it goes.
  await tester.pump(const Duration(seconds: 6));
  await _settle(tester);
  final create = find.text(_l10n.recipeCreationCreateRecipe);
  await tester.ensureVisible(create);
  await tester.tap(create);
  await _settle(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('an import arrives with its tags filled in, marked suggested',
      (tester) async {
    final handle = tester.ensureSemantics();
    final repo = _Repo();
    await _pumpImported(tester, service: _Service(), repo: repo);

    expect(find.text('Main'), findsOneWidget);
    expect(find.text('Quick'), findsOneWidget);
    expect(find.text(_l10n.recipeSuggestedTagsFrom('curry, 25 min')),
        findsOneWidget);
    expect(
      find.bySemanticsLabel(_l10n.recipeSuggestedTagSemantics('Main', 'curry')),
      findsOneWidget,
    );

    await _create(tester);
    expect(repo.created?.tags, ['Main', 'Quick']);
    handle.dispose();
  });

  testWidgets('a removed tag stays removed, even when the link is read again',
      (tester) async {
    final repo = _Repo();
    final service = _Service();
    await _pumpImported(tester, service: service, repo: repo);

    await tester.pump(const Duration(seconds: 6)); // the import's toast goes
    await tester.ensureVisible(find.text('Main'));
    await tester.pump();
    await tester.tap(find.text('Main'));
    await _settle(tester);
    expect(find.text('Main'), findsNothing);

    await tester.ensureVisible(find.text(_l10n.recipeCreationFetchDetails));
    await tester.pump();
    await tester.tap(find.text(_l10n.recipeCreationFetchDetails));
    await _settle(tester);
    expect(service.clips, 2, reason: 'the link was read again');
    expect(find.text('Main'), findsNothing);
    expect(find.text('Quick'), findsOneWidget);

    await _create(tester);
    expect(repo.created?.tags, ['Quick']);
  });

  testWidgets('tags take the spelling the household already uses',
      (tester) async {
    final repo = _Repo();
    await _pumpImported(
      tester,
      service: _Service(householdTags: ['Weeknight', 'quick', 'Mains']),
      repo: repo,
    );

    expect(find.text('Mains'), findsOneWidget);
    expect(find.text('quick'), findsOneWidget);
    await _create(tester);
    expect(repo.created?.tags, ['Mains', 'quick']);
  });

  testWidgets('a recipe already saved from the link says so, and still saves',
      (tester) async {
    final repo = _Repo(
      saved: Recipe(
        id: 'old-curry',
        title: 'Chicken curry',
        description: '',
        prepTime: 0,
        cookTime: 0,
        servings: 4,
        sourceUrl: _url,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      ),
    );
    await _pumpImported(tester, service: _Service(), repo: repo);

    expect(
        find.text(_l10n.recipeDuplicateFound('Chicken curry')), findsOneWidget);

    await _create(tester);
    expect(repo.created?.title, 'Easy chicken curry',
        reason: 'a second copy is the person\'s call');
  });

  testWidgets('Open it opens the saved recipe', (tester) async {
    final repo = _Repo(
      saved: Recipe(
        id: 'old-curry',
        title: 'Chicken curry',
        description: '',
        prepTime: 0,
        cookTime: 0,
        servings: 4,
        sourceUrl: _url,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      ),
    );
    await _pumpImported(tester, service: _Service(), repo: repo);

    await tester.tap(find.text(_l10n.recipeDuplicateOpen));
    await _settle(tester);
    expect(find.text('Recipe old-curry'), findsOneWidget);
  });

  testWidgets('in German at 360 wide, the tags and the line fit',
      (tester) async {
    final de = lookupAppLocalizations(const Locale('de'));
    final repo = _Repo(
      saved: Recipe(
        id: 'old-curry',
        title: 'Hähnchen-Curry nach Omas Art mit extra viel Gemüse',
        description: '',
        prepTime: 0,
        cookTime: 0,
        servings: 4,
        sourceUrl: _url,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      ),
    );
    await _pumpImported(
      tester,
      service: _Service(),
      repo: repo,
      locale: const Locale('de'),
      size: const Size(1080, 2340),
    );

    expect(find.text('Hauptgericht'), findsOneWidget);
    expect(find.text('Schnell'), findsOneWidget);
    expect(find.text(de.recipeDuplicateOpen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
