import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/screens/recipes/cook_mode_screen.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/app_icon.dart';
import 'package:mitlist/widgets/item_icon.dart';

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

Recipe _fakeRecipe({int servings = 4}) => Recipe(
      id: 'r1',
      title: 'Test Recipe',
      description: '',
      author: '',
      sourceUrl: '',
      videoUrl: '',
      imageUrl: null,
      prepTime: 10,
      cookTime: 20,
      servings: servings,
      nutritionJson: '',
      equipmentJson: '',
      imageOptions: const [],
      tags: const [],
      ratingValue: 0,
      ratingCount: 0,
      createdAt: DateTime(2024),
      updatedAt: DateTime(2024),
    );

RecipeIngredient _fakeIngredient(String id, String name,
        {double qty = 100, String unit = 'g'}) =>
    RecipeIngredient(
      id: id,
      recipeId: 'r1',
      name: name,
      quantity: qty,
      unit: unit,
      rawText: '',
    );

RecipeStep _fakeStep(String id, String desc, int pos) => RecipeStep(
      id: id,
      recipeId: 'r1',
      description: desc,
      position: pos,
    );

final _ingredients = [
  _fakeIngredient('i1', 'flour', qty: 300, unit: 'g'),
  _fakeIngredient('i2', 'sugar', qty: 100, unit: 'g'),
  _fakeIngredient('i3', 'butter', qty: 50, unit: 'g'),
];

final _steps = [
  _fakeStep('s1', 'Mix the flour and sugar together.', 0),
  _fakeStep('s2', 'Add butter and mix until crumbly.', 1),
  _fakeStep('s3', 'Bake for 25 min.', 2),
];

Widget _buildScreen({
  Recipe? recipe,
  List<RecipeIngredient>? ingredients,
  List<RecipeStep>? steps,
  int? servings,
  Locale? locale,
  ThemeData? theme,
}) {
  return ProviderScope(
    child: MaterialApp(
      locale: locale,
      theme: theme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: CookModeScreen(
        recipeId: 'r1',
        recipe: recipe ?? _fakeRecipe(),
        ingredients: ingredients ?? _ingredients,
        steps: steps ?? _steps,
        servings: servings,
      ),
    ),
  );
}

/// Cook mode pushed over another page, as it is from a recipe.
Widget _pushedScreen() {
  return ProviderScope(
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => CookModeScreen(
                recipeId: 'r1',
                recipe: _fakeRecipe(),
                ingredients: _ingredients,
                steps: _steps,
              ),
            )),
            child: const Text('recipe page'),
          ),
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  // -------------------------------------------------------------------------
  // Phase A — mise en place
  // -------------------------------------------------------------------------
  group('mise en place', () {
    testWidgets('shows recipe title', (tester) async {
      await tester.pumpWidget(_buildScreen());
      await tester.pump();
      expect(find.text('Test Recipe'), findsOneWidget);
    });

    testWidgets('shows Start cooking button', (tester) async {
      await tester.pumpWidget(_buildScreen());
      await tester.pump();
      // AppButton with solid variant uppercases text.
      expect(find.text('Start cooking'), findsOneWidget);
    });

    testWidgets('ingredients listed in mise en place', (tester) async {
      await tester.pumpWidget(_buildScreen());
      await tester.pump();
      // scaledLabel for flour at scale 1.0 includes "flour".
      expect(find.textContaining('flour'), findsAtLeastNWidgets(1));
    });

    testWidgets('servings stepper shows default servings', (tester) async {
      await tester.pumpWidget(_buildScreen(recipe: _fakeRecipe(servings: 4)));
      await tester.pump();
      expect(find.text('4'), findsOneWidget);
    });

    testWidgets('tapping + increases servings', (tester) async {
      await tester.pumpWidget(_buildScreen(recipe: _fakeRecipe(servings: 4)));
      await tester.pump();
      // Find plus button via Semantics widget wrapping it.
      final plusWidgets = find.byTooltip('More servings');
      expect(plusWidgets, findsOneWidget);
      await tester.tap(plusWidgets);
      await tester.pump();
      expect(find.text('5'), findsOneWidget);
    });

    testWidgets('scaled quantity updates after tapping stepper',
        (tester) async {
      await tester.pumpWidget(_buildScreen(recipe: _fakeRecipe(servings: 4)));
      await tester.pump();
      // At 4 servings, flour is 300g.
      expect(find.textContaining('300'), findsAtLeastNWidgets(1));
      // Tap + to 5 servings: 300 * (5/4) = 375.
      final plusWidgets = find.byTooltip('More servings');
      await tester.tap(plusWidgets);
      await tester.pump();
      expect(find.textContaining('375'), findsAtLeastNWidgets(1));
    });
  });

  // -------------------------------------------------------------------------
  // Phase B — cook flow
  // -------------------------------------------------------------------------
  group('cook flow', () {
    Future<void> startCooking(WidgetTester tester) async {
      await tester.pumpWidget(_buildScreen());
      await tester.pump();
      await tester.tap(find.text('Start cooking'));
      await tester.pump();
    }

    testWidgets('Start cooking reveals step 1 as current', (tester) async {
      await startCooking(tester);
      // Glance bar shows "Step 1 of 3".
      expect(find.text('Step 1 of 3'), findsOneWidget);
    });

    testWidgets('tapping Done advances to step 2', (tester) async {
      await startCooking(tester);
      expect(find.text('Step 1 of 3'), findsOneWidget);
      // The advance zone says "Next step".
      expect(find.text('Next step'), findsOneWidget);
      await tester.tap(find.text('Next step'));
      await tester.pump();
      expect(find.text('Step 2 of 3'), findsOneWidget);
    });

    testWidgets('tapping a later step jumps current to it', (tester) async {
      await startCooking(tester);
      expect(find.text('Step 1 of 3'), findsOneWidget);
      // Step 3's description text is visible as upcoming; tap it.
      await tester.tap(find.text('Bake for 25 min.').first);
      await tester.pump();
      expect(find.text('Step 3 of 3'), findsOneWidget);
    });

    testWidgets('finishing last step shows finished state', (tester) async {
      await startCooking(tester);
      // Advance through steps 1 and 2.
      await tester.tap(find.text('Next step'));
      await tester.pump();
      await tester.tap(find.text('Next step'));
      await tester.pump();
      // Now on last step (step 3), button shows "Finish".
      // On last step, the Done zone shows "Finish".
      expect(find.text('Finish'), findsOneWidget);
      await tester.tap(find.text('Finish'));
      await tester.pump();
      expect(find.text('Finished. Enjoy your meal.'), findsOneWidget);
    });

    testWidgets('Ingredients handle is visible during cook flow',
        (tester) async {
      await startCooking(tester);
      // The ingredients handle shows "Ingredients" label text.
      expect(find.text('Ingredients'), findsOneWidget);
    });

    testWidgets('current step shows large step label', (tester) async {
      await startCooking(tester);
      expect(find.text('Step 1'), findsOneWidget);
    });

    testWidgets('advancing through all steps reaches finished state',
        (tester) async {
      await startCooking(tester);
      for (int i = 0; i < _steps.length - 1; i++) {
        expect(find.text('Next step'), findsOneWidget);
        await tester.tap(find.text('Next step'));
        await tester.pump();
      }
      // On last step, Done zone shows "Finish".
      expect(find.text('Finish'), findsOneWidget);
      await tester.tap(find.text('Finish'));
      await tester.pump();
      expect(find.text('Finished. Enjoy your meal.'), findsOneWidget);
    });
  });

  // Journey 4: the meal plan's servings reach the stove, and leaving with a
  // timer running is never one stray tap.
  group('journey', () {
    late AppLocalizations l10n;

    Future<void> openCookMode(WidgetTester tester) async {
      await tester.pumpWidget(_pushedScreen());
      await tester.tap(find.text('recipe page'));
      await tester.pumpAndSettle();
      l10n = AppLocalizations.of(tester.element(find.text('Start cooking')))!;
      await tester.tap(find.text('Start cooking'));
      await tester.pump();
    }

    testWidgets('opens at the planned servings', (tester) async {
      await tester.pumpWidget(
          _buildScreen(recipe: _fakeRecipe(servings: 4), servings: 6));
      await tester.pump();
      expect(find.text('6'), findsOneWidget);
      // 300 g flour for 4 is 450 g for 6.
      expect(find.textContaining('450'), findsAtLeastNWidgets(1));
    });

    testWidgets('leaving with no timer running goes straight back',
        (tester) async {
      await openCookMode(tester);
      await tester.tap(find.byTooltip(l10n.cookModeExitTooltip));
      await tester.pumpAndSettle();
      expect(find.text('recipe page'), findsOneWidget);
    });

    testWidgets('leaving with a timer running asks first', (tester) async {
      await openCookMode(tester);
      await tester.tap(find.text('Bake for 25 min.').first);
      await tester.pump();
      await tester.tap(find.text('25 min'));
      await tester.pump();

      await tester.tap(find.byTooltip(l10n.cookModeExitTooltip));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(l10n.cookModeLeaveTitle), findsOneWidget);

      await tester.tap(find.text(l10n.cookModeKeepCooking));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Step 3 of 3'), findsOneWidget);

      // System back asks the same.
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(l10n.cookModeLeaveTitle), findsOneWidget);
      await tester.tap(find.text(l10n.cookModeLeaveConfirm));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('recipe page'), findsOneWidget);
    });
  });

  // Amounts, text size, timers and motion: cook mode with messy hands.
  group('reads well at the stove', () {
    testWidgets('amounts follow the reader\'s language', (tester) async {
      await tester.pumpWidget(_buildScreen(
        recipe: _fakeRecipe(servings: 4),
        servings: 5,
        locale: const Locale('de'),
      ));
      await tester.pump();
      // 50 g butter for 4 is 62.5 g for 5, written the German way.
      expect(find.textContaining('62,5 g'), findsOneWidget);
    });

    testWidgets('a line without an amount reads as written when scaled',
        (tester) async {
      await tester.pumpWidget(_buildScreen(
        recipe: _fakeRecipe(servings: 4),
        servings: 8,
        ingredients: [
          ..._ingredients,
          _fakeIngredient('i4', 'salt', qty: 0, unit: ''),
        ],
      ));
      await tester.pump();
      expect(
        find.textContaining(RegExp(r'^salt$', caseSensitive: false),
            findRichText: true),
        findsOneWidget,
      );
      expect(find.textContaining('unscaled'), findsNothing);
    });

    testWidgets('a step naming ingredients follows the system text size',
        (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(_buildScreen());
      await tester.pump();
      await tester.tap(find.text('Start cooking'));
      await tester.pump();

      // "Mix the flour and sugar together." names two ingredients.
      final step = find.byWidgetPredicate((w) =>
          w is RichText && w.text.toPlainText().startsWith('Mix the flour'));
      expect(step, findsOneWidget);
      expect(
          tester.renderObject<RenderParagraph>(step).textScaler.scale(10), 20);
    });

    testWidgets('two timers ending together buzz once and both chips show done',
        (tester) async {
      var buzzes = 0;
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') buzzes++;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.pumpWidget(_buildScreen(steps: [
        _fakeStep('s1', 'Simmer 1 min, then rest 1 min.', 0),
      ]));
      await tester.pump();
      final l10n =
          AppLocalizations.of(tester.element(find.text('Start cooking')))!;
      await tester.tap(find.text('Start cooking'));
      await tester.pump();

      expect(find.text('1 min'), findsNWidgets(2));
      final chip = find.ancestor(
        of: find.text('1 min').first,
        matching: find.byType(GestureDetector),
      );
      expect(tester.getSize(chip.first).height, greaterThanOrEqualTo(44));
      await tester.tap(find.text('1 min').first);
      await tester.pump();
      await tester.tap(find.text('1 min'));
      await tester.pump();
      buzzes = 0;

      await tester.pump(const Duration(seconds: 62));
      await tester.pump(const Duration(seconds: 1));
      expect(buzzes, 1);
      expect(
        find.byWidgetPredicate((w) =>
            w is Semantics && w.properties.label == l10n.cookModeTimerDone),
        findsNWidgets(2),
      );
      await tester.pump(const Duration(seconds: 5));
    });

    test('cook mode times its motion with the motion tokens', () {
      final source =
          File('lib/screens/recipes/cook_mode_screen.dart').readAsStringSync();
      expect(RegExp(r'Duration\(milliseconds').hasMatch(source), isFalse);
    });
  });
  // -------------------------------------------------------------------------
  // Calm finish and ingredient pictures (plans/064)
  // -------------------------------------------------------------------------
  group('calm', () {
    testWidgets(
        'a timer running out names its step in one toast, with no flash over '
        'the screen', (tester) async {
      var buzzes = 0;
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') buzzes++;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.pumpWidget(_buildScreen(steps: [
        _fakeStep('s1', 'Mix the flour and sugar together.', 0),
        _fakeStep('s2', 'Rest the dough 1 min.', 1),
      ]));
      await tester.pump();
      final l10n =
          AppLocalizations.of(tester.element(find.text('Start cooking')))!;
      await tester.tap(find.text('Start cooking'));
      await tester.pump();
      await tester.tap(find.text('Next step'));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('1 min'));
      await tester.pump();
      buzzes = 0;

      await tester.pump(const Duration(seconds: 62));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text(l10n.cookModeTimerDoneStep(2, '1 min')), findsOneWidget);
      // Good news, not a warning: the toast carries the circled tick.
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.byWidgetPredicate(
              (w) => w is AppIcon && w.name == 'checkCircle'),
        ),
        findsOneWidget,
      );
      expect(buzzes, 1);
      final primary = Theme.of(tester.element(find.byType(CookModeScreen)))
          .colorScheme
          .primary;
      final screen = tester.getSize(find.byType(CookModeScreen));
      final flashes = find.byType(ColoredBox).evaluate().where((e) {
        final color = (e.widget as ColoredBox).color;
        return color.a > 0 &&
            (color.toARGB32() & 0xFFFFFF) == (primary.toARGB32() & 0xFFFFFF) &&
            e.size == screen;
      });
      expect(flashes, isEmpty);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets(
        'a running timer is not a second solid orange beside Next step, and '
        'the step label is the accent as text', (tester) async {
      await tester.pumpWidget(_buildScreen(
        theme: MitlistTheme.light,
        steps: [_fakeStep('s1', 'Simmer 1 min.', 0)],
      ));
      await tester.pump();
      await tester.tap(find.text('Start cooking'));
      await tester.pump();
      await tester.tap(find.text('1 min'));
      await tester.pump(const Duration(seconds: 1));

      final context = tester.element(find.byType(CookModeScreen));
      final primary = Theme.of(context).colorScheme.primary;
      final chip = find.ancestor(
        of: find
            .byWidgetPredicate((w) => w is AppIcon && w.name == 'clockOutline'),
        matching: find.byType(AnimatedContainer),
      );
      final fill = (tester.widget<AnimatedContainer>(chip.first).decoration!
              as BoxDecoration)
          .color;
      expect(fill, isNot(primary));
      expect(tester.widget<Text>(find.text('Step 1')).style?.color,
          MitlistTones.of(context).primaryText);
      await tester.pump(const Duration(seconds: 62));
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('the gather list shows each ingredient\'s picture',
        (tester) async {
      await tester.pumpWidget(_buildScreen());
      await tester.pump();
      expect(find.byType(ItemIcon), findsNWidgets(_ingredients.length));
    });

    testWidgets('the ingredients sheet while cooking shows their pictures',
        (tester) async {
      await tester.pumpWidget(_buildScreen());
      await tester.pump();
      final l10n =
          AppLocalizations.of(tester.element(find.text('Start cooking')))!;
      await tester.tap(find.text('Start cooking'));
      await tester.pump();
      expect(find.byType(ItemIcon), findsNothing);
      await tester.tap(find.text(l10n.cookModeIngredients));
      await tester.pumpAndSettle();
      expect(find.byType(ItemIcon), findsNWidgets(_ingredients.length));
    });
  });
}
