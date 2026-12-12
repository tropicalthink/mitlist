import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/screens/money/expenses_controller.dart';
import 'package:mitlist/screens/money/widgets/expense_timeline_body.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/utils/expense_categories.dart';
import 'package:mitlist/widgets/intl_locale_scope.dart';

// Money rows in every language, with the real fonts: the space a language
// puts between a number and its currency ("18,20 €", "€ 18,20") stays a
// narrow space, not a whole monospace cell; and in German on a 360 dp phone,
// at 100 % and 200 % text, the category under a row is never cut.

Future<void> _loadFonts() async {
  for (final (family, file) in const [
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('Inter', 'assets/fonts/InterVariable.ttf'),
    ('JetBrains Mono', 'assets/fonts/JetBrainsMono.ttf'),
  ]) {
    final loader = FontLoader(family)
      ..addFont(File(file)
          .readAsBytes()
          .then((bytes) => ByteData.view(bytes.buffer)));
    await loader.load();
  }
}

const _categories = ['groceries', 'dining', 'utilities', 'household'];

ExpenseDisplay _expense(String id, String category) => ExpenseDisplay(
      id: id,
      description: 'Wocheneinkauf',
      amount: 54.6,
      baseAmount: 54.6,
      fxRate: 1,
      baseCurrency: 'EUR',
      payer: 'Jonas',
      currency: 'EUR',
      category: category,
      date: DateTime(2026, 1, 2),
      createdAt: DateTime(2026, 1, 2),
      myNetMinor: -1820,
    );

Future<void> _pumpRows(WidgetTester tester, String language,
    {double scale = 1}) async {
  await tester.binding.setSurfaceSize(const Size(360, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final scroll = ScrollController();
  addTearDown(scroll.dispose);
  await tester.pumpWidget(ProviderScope(
    child: MaterialApp(
      theme: MitlistTheme.light,
      locale: Locale(language),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => IntlLocaleScope(
        child: MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
      ),
      home: Scaffold(
        body: ExpenseTimelineBody(
          groups: [
            ExpenseGroupDisplay(
              label: 'Heute',
              date: DateTime(2026, 1, 2),
              expenses: [
                for (final c in _categories) _expense(c, c),
              ],
            ),
          ],
          controller: scroll,
          isLoadingMore: false,
          hasPageError: false,
          onRefresh: () async {},
          onAddExpense: () {},
          onOpenExpense: (_) {},
        ),
      ),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  setUpAll(_loadFonts);

  for (final language in const ['en', 'de', 'fr', 'es', 'nl']) {
    testWidgets('$language: the space before or after the currency is narrow',
        (tester) async {
      await _pumpRows(tester, language);
      final share = find.byKey(const ValueKey('expense-row-share')).first;
      final p = tester.renderObject<RenderParagraph>(share);
      final text = p.text.toPlainText();
      final amount = RegExp(r'[€\d][\d.,\s€]*[\d€]').allMatches(text).last;
      final fontSize =
          DefaultTextStyle.of(tester.element(share)).style.fontSize ?? 14;
      for (var i = amount.start; i < amount.end; i++) {
        if (text[i].trim().isNotEmpty) continue;
        final box = p
            .getBoxesForSelection(
                TextSelection(baseOffset: i, extentOffset: i + 1))
            .single;
        expect(box.right - box.left, lessThan(fontSize * 0.4),
            reason: 'the space in "${amount[0]}" is as wide as a digit');
      }
    });
  }

  for (final scale in const [1.0, 2.0]) {
    testWidgets(
        'German, 360 dp, ${(scale * 100).round()} % text: every category reads whole',
        (tester) async {
      await _pumpRows(tester, 'de', scale: scale);
      final l10n = lookupAppLocalizations(const Locale('de'));
      for (final c in _categories) {
        final label = expenseCategoryLabel(l10n, c);
        final shown = tester
            .renderObjectList<RenderParagraph>(find.byType(RichText))
            .where((p) => p.text.toPlainText().contains(label));
        expect(shown, isNotEmpty, reason: '"$label" is not on screen');
        for (final p in shown) {
          expect(p.didExceedMaxLines, isFalse,
              reason: '"${p.text.toPlainText()}" is cut');
        }
      }
      // Nor what the reader owes beside it.
      for (final p in tester.renderObjectList<RenderParagraph>(
          find.byKey(const ValueKey('expense-row-share')))) {
        expect(p.didExceedMaxLines, isFalse,
            reason: '"${p.text.toPlainText()}" is cut');
      }
      expect(tester.takeException(), isNull);
    });
  }
}
