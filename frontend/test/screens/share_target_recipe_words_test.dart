import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/share_target_screen.dart';
import 'package:mitlist/widgets/app_button.dart';

// A link shared into the app as a recipe, by a German reader: the recipe
// keeps the shared words as they were and the link as its source, with no
// English added to either, and the screen reader hears no English either.

class _Recipes implements RecipeRepository {
  CreateRecipeRequest? created;

  @override
  Future<Recipe> createRecipeOfflineFirst(CreateRecipeRequest req) async {
    created = req;
    final now = DateTime.utc(2026, 1, 1);
    return Recipe(
      id: 'r1',
      title: req.title,
      description: req.description,
      prepTime: 0,
      cookTime: 0,
      servings: 1,
      visibility: RecipeVisibility.private,
      createdAt: now,
      updatedAt: now,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  testWidgets('a link shared as a recipe adds no English to it',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(500, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final recipes = _Recipes();
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        recipeRepositoryProvider.overrideWith((ref) async => recipes),
      ],
      child: MaterialApp(
        locale: const Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const ShareTargetScreen(),
            )),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final l10n =
        AppLocalizations.of(tester.element(find.byType(ShareTargetScreen)))!;

    const shared = 'Pfannkuchen\nhttps://example.com/pfannkuchen';
    await tester.enterText(find.byType(TextField), shared);
    await tester.tap(find.text(l10n.shareTargetDestRecipes));
    await tester.pump();

    expect(find.bySemanticsLabel(RegExp('selected')), findsNothing);
    expect(
      tester.getSemantics(
          find.bySemanticsLabel(RegExp(l10n.shareTargetDestRecipes)).first),
      containsSemantics(isSelected: true),
    );

    await tester.tap(find.widgetWithText(AppButton, l10n.commonSave));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(recipes.created, isNotNull);
    expect(recipes.created!.description, shared);
    expect(recipes.created!.sourceUrl, 'https://example.com/pfannkuchen');
    semantics.dispose();
  });
}
