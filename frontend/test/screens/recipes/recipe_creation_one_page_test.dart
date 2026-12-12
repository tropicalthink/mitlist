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
import 'package:mitlist/widgets/app_input.dart';

// A new recipe is one page: pick how to start, then name, ingredients and
// steps, with the rest folded away. No wizard, nothing preselected.

Group _group(int members) => Group(
      id: '11111111-1111-1111-1111-111111111111',
      name: 'Flat',
      memberCount: members,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

class _Repo implements RecipeRepository {
  CreateRecipeRequest? created;

  @override
  Future<Recipe> createRecipeOfflineFirst(CreateRecipeRequest req) async {
    created = req;
    return Recipe(
      id: 'r1',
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
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Future<_Repo> _pump(
  WidgetTester tester, {
  int members = 1,
  Widget screen = const RecipeCreationScreen(),
}) async {
  await tester.binding.setSurfaceSize(const Size(800, 2000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final repo = _Repo();
  final router = GoRouter(routes: [
    GoRoute(
      path: '/',
      builder: (context, _) => Scaffold(
        body: TextButton(
          onPressed: () => context.push('/create'),
          child: const Text('open'),
        ),
      ),
    ),
    GoRoute(path: '/create', builder: (_, __) => screen),
  ]);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      cachedGroupsProvider.overrideWith((ref) async => [_group(members)]),
      recipeRepositoryProvider.overrideWith((ref) async => repo),
      grocerySeedProvider.overrideWith((ref) async {}),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets('opens on the choice of how to start, nothing picked',
      (tester) async {
    await _pump(tester);

    expect(find.text('Type it in'), findsOneWidget);
    expect(find.text('Paste a link or recipe'), findsOneWidget);
    expect(find.text('Link or recipe text'), findsNothing);
    expect(find.text('Create recipe'), findsNothing);
    expect(find.textContaining('Next'), findsNothing);
  });

  testWidgets('typing it in: one page, details folded, saved from there',
      (tester) async {
    final repo = await _pump(tester);
    await tester.tap(find.text('Type it in'));
    await tester.pumpAndSettle();

    expect(find.text('Ingredients'), findsOneWidget);
    expect(find.text('Steps'), findsOneWidget);
    expect(find.text('Prep (min)'), findsNothing);
    expect(find.text('Link or recipe text'), findsNothing);
    expect(find.textContaining('No ingredients yet'), findsNothing);
    expect(find.text('0 ingredients'), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'Lentil soup');
    await tester.tap(find.text('More details'));
    await tester.pumpAndSettle();
    expect(find.text('Prep (min)'), findsOneWidget);
    await tester.enterText(
        find.descendant(
          of: find.widgetWithText(AppInput, 'Prep (min)'),
          matching: find.byType(TextField),
        ),
        '15');

    await tester.tap(find.text('Create recipe'));
    await tester.pumpAndSettle();
    expect(repo.created?.title, 'Lentil soup');
    expect(repo.created?.prepTime, 15);
    expect(find.text('open'), findsOneWidget, reason: 'the page closed');
  });

  testWidgets(
      'a typed ingredient line is saved as written, for the server '
      'to read', (tester) async {
    final repo = await _pump(tester,
        screen: const RecipeCreationScreen(
          initialTitle: 'Salsa',
          initialIngredients: '2 red onions',
        ));

    await tester.tap(find.text('Create recipe'));
    await tester.pumpAndSettle();
    // Not "onions" with an amount of "2 red": the line goes whole and the
    // server reads it with the importer's parser.
    expect(repo.created?.ingredients.map((i) => i.toJson()), [
      {'name': '', 'quantity': '', 'unit': '', 'raw_text': '2 red onions'},
    ]);
  });

  testWidgets('alone in the house there is no sharing switch', (tester) async {
    await _pump(tester, members: 1);
    await tester.tap(find.text('Type it in'));
    await tester.pumpAndSettle();
    expect(find.text('Save for household'), findsNothing);
  });

  testWidgets('with housemates the sharing switch is there', (tester) async {
    await _pump(tester, members: 2);
    await tester.tap(find.text('Type it in'));
    await tester.pumpAndSettle();
    expect(find.text('Save for household'), findsOneWidget);
  });

  testWidgets('opened for a link, it shows the link field at once',
      (tester) async {
    await _pump(tester,
        screen: const RecipeCreationScreen(startWithLink: true));
    expect(find.text('Link or recipe text'), findsOneWidget);
    expect(find.text('Create recipe'), findsOneWidget);
  });
}
