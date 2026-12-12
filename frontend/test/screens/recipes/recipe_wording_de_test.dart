import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/screens/recipes/cook_mode_screen.dart';
import 'package:mitlist/screens/recipes/recipe_creation_screen.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/widgets/app_button.dart';

// Recipe wording a German reader sees, with no English left in it.

Widget _german(Widget home, {List<Override> overrides = const []}) =>
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        locale: const Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    );

class _Clipper implements RecipeService {
  @override
  Future<RecipeClipResponse> clipRecipeFromUrl(String url) async =>
      const RecipeClipResponse(
        title: 'Pfannkuchen',
        sourceUrl: 'https://example.com/pfannkuchen',
        instructionsMd: 'Mehl und Eier verrühren.\n\nIn der Pfanne backen.',
        prepTimeMinutes: null,
        cookTimeMinutes: null,
        servings: null,
        ingredients: [
          RecipeClipIngredient(rawText: '200 g Mehl'),
          RecipeClipIngredient(rawText: '2 Eier'),
          RecipeClipIngredient(rawText: '300 ml Milch'),
        ],
        imageUrl: null,
        imageOptions: [],
        tags: [],
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  testWidgets(
      'cook mode writes an amount it cannot scale as the recipe does, in German',
      (tester) async {
    final now = DateTime.utc(2026, 1, 1);
    await tester.pumpWidget(_german(CookModeScreen(
      recipeId: 'r1',
      recipe: Recipe(
        id: 'r1',
        title: 'Suppe',
        description: '',
        prepTime: 0,
        cookTime: 0,
        servings: 2,
        visibility: RecipeVisibility.private,
        createdAt: now,
        updatedAt: now,
      ),
      ingredients: const [
        RecipeIngredient(
          id: 'i1',
          recipeId: 'r1',
          name: 'Salz',
          quantity: 0,
          unit: '',
          rawText: 'eine Prise Salz',
        ),
      ],
      steps: const [],
      servings: 4,
    )));
    await tester.pump();

    // No amount to scale: the line as written, with no English beside it.
    expect(find.textContaining('Eine Prise Salz'), findsWidgets);
    expect(find.textContaining('unscaled'), findsNothing);
  });

  testWidgets('importing a recipe link counts what came over in German',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(500, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_german(
      const RecipeCreationScreen(startWithLink: true),
      overrides: [
        recipeServiceProviderAsync.overrideWith((ref) async => _Clipper()),
        cachedGroupsProvider.overrideWith((ref) async => const []),
      ],
    ));
    await tester.pump();
    final l10n =
        AppLocalizations.of(tester.element(find.byType(RecipeCreationScreen)))!;

    await tester.enterText(
        find.byType(EditableText).first, 'https://example.com/pfannkuchen');
    await tester.pump();
    await tester
        .tap(find.widgetWithText(AppButton, l10n.recipeCreationFetchDetails));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('3 Zutaten und 2 Schritte importiert'), findsOneWidget);
    expect(find.textContaining('ingredient'), findsNothing);
  });

  testWidgets('the ingredient and step editors count and name in German',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(500, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_german(
      const RecipeCreationScreen(startWithLink: true),
      overrides: [
        recipeServiceProviderAsync.overrideWith((ref) async => _Clipper()),
        cachedGroupsProvider.overrideWith((ref) async => const []),
      ],
    ));
    await tester.pump();
    final l10n =
        AppLocalizations.of(tester.element(find.byType(RecipeCreationScreen)))!;

    await tester.enterText(
        find.byType(EditableText).first, 'https://example.com/pfannkuchen');
    await tester.pump();
    await tester
        .tap(find.widgetWithText(AppButton, l10n.recipeCreationFetchDetails));
    // Past the import toast, which sits over the bottom bar.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(find.text(l10n.recipeCreationSteps), findsOneWidget);
    expect(find.text('3 Zutaten'), findsOneWidget);
    expect(find.text('2 Schritte'), findsOneWidget);
    expect(find.byTooltip('Zutat 2 entfernen'), findsOneWidget);
    expect(find.byTooltip('Schritt 2 entfernen'), findsOneWidget);

    await tester.tap(find.byTooltip('Schritt 2 entfernen'));
    await tester.pump();
    await tester.tap(find.byTooltip('Schritt 1 entfernen'));
    await tester.pump();

    // Nothing left to count: the count goes, with no English in its place.
    expect(find.text('1 Schritt'), findsNothing);
    expect(find.text('0 Schritte'), findsNothing);
    expect(find.textContaining('step'), findsNothing);
  });
}
