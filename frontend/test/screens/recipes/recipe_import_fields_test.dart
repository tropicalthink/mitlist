import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/recipes/recipe_creation_screen.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/app_input.dart';

// What an imported recipe link puts in the form: the server sends a page's
// yield as written ("4 Portionen") and an empty title for a page without one.

class _Clipper implements RecipeService {
  _Clipper(this.json);
  final Map<String, dynamic> json;

  @override
  Future<RecipeClipResponse> clipRecipeFromUrl(String url) async =>
      RecipeClipResponse.fromJson(json);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Recipes implements RecipeRepository {
  CreateRecipeRequest? saved;

  @override
  Future<Recipe> createRecipeOfflineFirst(CreateRecipeRequest req) async {
    saved = req;
    final now = DateTime.utc(2026, 1, 1);
    return Recipe(
      id: 'r1',
      title: req.title,
      description: req.description,
      prepTime: req.prepTime,
      cookTime: req.cookTime,
      servings: req.servings,
      visibility: req.visibility,
      createdAt: now,
      updatedAt: now,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Map<String, dynamic> _page({String? title, String? servings}) => {
      if (title != null) 'title': title,
      'source_url': 'https://www.example.com/pfannkuchen',
      'instructions_md': 'Mehl und Eier verrühren.\n\nIn der Pfanne backen.',
      if (servings != null) 'servings': servings,
      'ingredients': [
        {'raw_text': '200 g Mehl'},
        {'raw_text': '2 Eier'},
      ],
    };

Future<AppLocalizations> _import(
  WidgetTester tester,
  Map<String, dynamic> page, {
  Locale locale = const Locale('en'),
  _Recipes? recipes,
}) async {
  await tester.binding.setSurfaceSize(const Size(500, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final router = GoRouter(initialLocation: '/new', routes: [
    GoRoute(
      path: '/',
      builder: (_, __) => const Text('HOME'),
      routes: [
        GoRoute(
          path: 'new',
          builder: (_, __) => const RecipeCreationScreen(startWithLink: true),
        ),
      ],
    ),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      recipeServiceProviderAsync.overrideWith((ref) async => _Clipper(page)),
      if (recipes != null)
        recipeRepositoryProvider.overrideWith((ref) async => recipes),
      cachedGroupsProvider.overrideWith((ref) async => const []),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  ));
  await tester.pump();
  final l10n =
      AppLocalizations.of(tester.element(find.byType(RecipeCreationScreen)))!;
  await tester.enterText(
      find.byType(EditableText).first, 'https://www.example.com/pfannkuchen');
  await tester.pump();
  await tester
      .tap(find.widgetWithText(AppButton, l10n.recipeCreationFetchDetails));
  // Past the import toast, which sits over the bottom bar.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
  return l10n;
}

/// Opens the form's "More details" fold, where servings sit.
Future<void> _moreDetails(WidgetTester tester, AppLocalizations l10n) async {
  final fold = find.text(l10n.recipeCreationMoreDetails);
  await tester.ensureVisible(fold);
  await tester.tap(fold);
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

String _field(WidgetTester tester, String label) => tester
    .widget<EditableText>(find.descendant(
      of: find.byWidgetPredicate((w) => w is AppInput && w.label == label),
      matching: find.byType(EditableText),
    ))
    .controller
    .text;

void main() {
  for (final (words, want) in [
    ('4 Portionen', '4'),
    ('Serves 4', '4'),
    ('6 servings', '6'),
  ]) {
    testWidgets('an imported yield of "$words" fills servings with $want',
        (tester) async {
      final l10n =
          await _import(tester, _page(title: 'Pfannkuchen', servings: words));

      await _moreDetails(tester, l10n);

      expect(_field(tester, l10n.recipeCreationServingsLabel), want);
    });
  }

  testWidgets('the server\'s servings_count wins over the words',
      (tester) async {
    final l10n = await _import(tester, {
      ..._page(title: 'Pfannkuchen', servings: 'Makes 2 trays (12 pieces)'),
      'servings_count': 12,
    });

    await _moreDetails(tester, l10n);

    expect(_field(tester, l10n.recipeCreationServingsLabel), '12');
  });

  Future<_Recipes> importNutritionAndSave(
      WidgetTester tester, String? typed) async {
    final recipes = _Recipes();
    final l10n = await _import(
        tester,
        {
          ..._page(title: 'Pfannkuchen'),
          'nutrition': {'calories': '435 calories', 'proteinContent': '43 g'},
        },
        locale: const Locale('de'),
        recipes: recipes);
    await _moreDetails(tester, l10n);
    expect(_field(tester, l10n.recipeCreationNutritionInput),
        '435\u{a0}kcal · 43\u{a0}g Eiweiß');
    if (typed != null) {
      await tester.enterText(
          find.descendant(
            of: find.byWidgetPredicate((w) =>
                w is AppInput && w.label == l10n.recipeCreationNutritionInput),
            matching: find.byType(EditableText),
          ),
          typed);
      await tester.pump();
    }
    await tester
        .tap(find.widgetWithText(AppButton, l10n.recipeCreationCreateRecipe));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    return recipes;
  }

  testWidgets('imported nutrition shows in the form and is saved as it came',
      (tester) async {
    final recipes = await importNutritionAndSave(tester, null);
    expect(jsonDecode(recipes.saved!.nutritionJson),
        {'calories': '435 calories', 'proteinContent': '43 g'});
  });

  testWidgets('nutrition typed over an import is what is saved',
      (tester) async {
    final recipes = await importNutritionAndSave(tester, '500 kcal, leicht');
    expect(
        jsonDecode(recipes.saved!.nutritionJson), {'note': '500 kcal, leicht'});
    expect(recipes.saved!.description, isNot(contains('500 kcal')));
  });

  for (final (name, page) in [
    ('an empty title', _page(title: '')),
    ('no title', _page()),
    ("an older server's English placeholder", _page(title: 'Untitled Recipe')),
  ]) {
    testWidgets('a page with $name saves under the site\'s name, in German',
        (tester) async {
      final recipes = _Recipes();
      final l10n = await _import(tester, page,
          locale: const Locale('de'), recipes: recipes);

      await tester
          .tap(find.widgetWithText(AppButton, l10n.recipeCreationCreateRecipe));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }

      expect(recipes.saved?.title, 'Rezept von example.com');
    });
  }
}
