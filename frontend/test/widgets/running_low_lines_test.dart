import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/grocery_provider.dart';
import 'package:mitlist/services/learning_service.dart';
import 'package:mitlist/services/restock_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/list/list_suggestion_line.dart';
import 'package:mitlist/widgets/list/running_low_lines.dart';

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/// Two pre-built suggestions used across several tests.
const _milk = RestockSuggestion(
  canonicalItemId: 'c1',
  name: 'Milk',
  intervalDays: 7,
  daysSince: 9,
  reason: RestockReason.due,
);
const _eggs = RestockSuggestion(
  canonicalItemId: 'c2',
  name: 'Eggs',
  intervalDays: 5,
  daysSince: 6,
  reason: RestockReason.goesWith,
);

/// Pumps [RunningLowLines] inside a localized [MaterialApp] backed by a
/// [ProviderScope] that overrides [runningLowProvider] with [suggestions].
Future<void> _pumpStrip(
  WidgetTester tester, {
  required List<RestockSuggestion> suggestions,
  Set<String> currentItemNames = const {},
  void Function(RestockSuggestion)? onAdd,
  bool open = true,
  LearningService? learning,
  Locale? locale,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        runningLowProvider('g1').overrideWith(
          (ref) async => suggestions,
        ),
        if (learning != null)
          learningServiceProvider.overrideWithValue(learning),
      ],
      child: MaterialApp(
        theme: MitlistTheme.light,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: RunningLowLines(
            groupId: 'g1',
            currentItemNames: currentItemNames,
            onAdd: onAdd ?? (_) {},
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final toggle = find.byKey(const ValueKey('running-low-toggle'));
  if (open && toggle.evaluate().isNotEmpty) {
    await tester.tap(toggle);
    await tester.pumpAndSettle();
  }
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  setUpAll(() async {
    await (FontLoader('Inter')
          ..addFont(rootBundle.load('assets/fonts/InterVariable.ttf')))
        .load();
  });

  group('RunningLowLines', () {
    // 1. Renders suggestions
    testWidgets('shows a line for each suggestion', (tester) async {
      await _pumpStrip(tester, suggestions: [_milk, _eggs]);

      expect(find.text('Milk'), findsOneWidget);
      expect(find.text('Eggs'), findsOneWidget);
      // Each line says why, in words.
      expect(find.text('Every week or so, last bought 9 days ago'),
          findsOneWidget);
      expect(find.text('Goes with this list'), findsOneWidget);
      expect(find.text('2 things running low'), findsOneWidget);
    });

    testWidgets('starts folded into one row that says how many',
        (tester) async {
      await _pumpStrip(tester, suggestions: [_milk, _eggs], open: false);

      expect(find.text('2 things running low'), findsOneWidget);
      expect(find.text('Milk'), findsNothing);

      await tester.tap(find.text('2 things running low'));
      await tester.pumpAndSettle();
      expect(find.text('Milk'), findsOneWidget);
    });

    // 2. Excludes current items
    testWidgets('excludes items whose name is in currentItemNames',
        (tester) async {
      await _pumpStrip(
        tester,
        suggestions: [_milk, _eggs],
        currentItemNames: {'milk'}, // lowercased match
      );

      expect(find.text('Milk'), findsNothing);
      expect(find.text('Eggs'), findsOneWidget);
    });

    // 3. Empty → invisible (no heading or card text)
    testWidgets('renders nothing when suggestions list is empty',
        (tester) async {
      await _pumpStrip(tester, suggestions: []);

      // No heading and no card names should appear.
      expect(find.text('Running low'), findsNothing);
      expect(find.text('Milk'), findsNothing);
      expect(find.text('Eggs'), findsNothing);
    });

    // 4. Tap calls onAdd with the correct suggestion
    testWidgets('tapping a line calls onAdd with matching suggestion',
        (tester) async {
      RestockSuggestion? added;

      await _pumpStrip(
        tester,
        suggestions: [_milk, _eggs],
        onAdd: (s) => added = s,
      );

      await tester.tap(find.text('Eggs'));
      await tester.pumpAndSettle();

      expect(added, isNotNull);
      expect(added!.canonicalItemId, 'c2');
    });

    testWidgets('a swiped-away line goes at once, and the household hears it',
        (tester) async {
      final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
          closeStreamsSynchronously: true));
      addTearDown(db.close);
      final learning = LearningService(db);
      await _pumpStrip(tester, suggestions: [_milk, _eggs], learning: learning);

      await tester.drag(find.text('Milk'), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.text('Milk'), findsNothing);
      expect(find.text('Eggs'), findsOneWidget);
      expect((await learning.wavedAway('g1')).keys, ['c1']);
      expect(await db.getOutboxOpsByType(LearningService.outboxType),
          hasLength(1));
    });

    for (final locale in AppLocalizations.supportedLocales) {
      testWidgets('the reason fits a phone 360 wide in $locale',
          (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await _pumpStrip(tester, locale: locale, suggestions: const [
          RestockSuggestion(
            canonicalItemId: 'c3',
            name: 'Waschmittel für Buntwäsche',
            intervalDays: 75,
            daysSince: 82,
            reason: RestockReason.due,
          ),
        ]);
        expect(tester.takeException(), isNull);
        final reason = tester
            .renderObjectList<RenderParagraph>(find.descendant(
                of: find.byType(ListSuggestionLine),
                matching: find.byType(RichText)))
            .firstWhere((p) => p.text.toPlainText().contains('82'));
        expect(reason.didExceedMaxLines, isFalse);
      });
    }

    testWidgets('shows at most three', (tester) async {
      await _pumpStrip(tester, suggestions: [
        for (var i = 0; i < 5; i++)
          RestockSuggestion(
            canonicalItemId: 'x$i',
            name: 'Thing $i',
            intervalDays: 7,
            daysSince: 8,
            reason: RestockReason.usual,
          ),
      ]);
      expect(find.textContaining('Thing '), findsNWidgets(3));
    });
  });
}
