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

ExpenseDisplay _expense(String id, String category, {int? myNet = -1820}) =>
    ExpenseDisplay(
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
      myNetMinor: myNet,
    );

/// One whose share is worked out when somebody asks, as Money's own are.
class _Asked extends ExpenseDisplay {
  _Asked(this.net, this.by, {double base = 54.6})
      : super(
          id: 'asked',
          description: 'Wocheneinkauf',
          amount: 54.6,
          baseAmount: base,
          fxRate: 1,
          baseCurrency: 'EUR',
          payer: 'Jonas',
          currency: 'EUR',
          category: 'groceries',
          date: DateTime(2026, 1, 2),
          createdAt: DateTime(2026, 1, 2),
        );

  final int net;
  final Set<_Asked> by;

  @override
  int? get myNetMinor {
    by.add(this);
    return net;
  }
}

Future<void> _pumpRows(WidgetTester tester, String language,
    {double scale = 1, List<ExpenseDisplay>? expenses}) async {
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
              expenses: expenses ??
                  [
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

  for (final scale in const [1.0, 2.0]) {
    testWidgets(
        'German, 360 dp, ${(scale * 100).round()} % text: every row has the same shape',
        (tester) async {
      // A row that would fit beside its amount (no category, nothing owed)
      // between rows that need the amounts under their words.
      await _pumpRows(tester, 'de', scale: scale, expenses: [
        _expense('a', 'groceries'),
        _expense('b', 'other', myNet: null),
        _expense('c', 'utilities'),
      ]);
      final shapes = <bool>{};
      for (final badge in tester
          .widgetList(find.byWidgetPredicate(
              (w) => w.runtimeType.toString() == 'MemberBadge'))
          .toList()
          .asMap()
          .keys) {
        final row = find
            .ancestor(
                of: find
                    .byWidgetPredicate(
                        (w) => w.runtimeType.toString() == 'MemberBadge')
                    .at(badge),
                matching: find.byType(InkWell))
            .first;
        final description = tester.getRect(find
            .descendant(of: row, matching: find.text('Wocheneinkauf'))
            .first);
        final amount = tester.getRect(find
            .descendant(of: row, matching: find.textContaining('54,60'))
            .first);
        // Under the words, or beside them.
        shapes.add(amount.top >= description.bottom);
      }
      expect(shapes, hasLength(1),
          reason: 'some rows have their amounts beside the words, '
              'others under them');
    });
  }

  // The timeline asks every expense whether its words fit beside its
  // amounts. It measures a line once per shape, with zeros for the figures,
  // which must be exactly as wide as the line itself.
  for (final language in const ['en', 'de', 'fr', 'es', 'nl']) {
    testWidgets('$language: a share line is as wide as its shape in zeros',
        (tester) async {
      await _pumpRows(tester, language);
      final context = tester.element(find.byType(ExpenseTimelineBody));
      for (final net in const [
        -1,
        7,
        -19,
        111,
        -1820,
        4747,
        -98765,
        123456,
        -7111111,
        99999999,
      ]) {
        for (final currency in const ['EUR', 'USD', 'CHF', 'JPY', 'SEK']) {
          final widths = ExpenseTimelineBody.shareLineWidths(
            context,
            ExpenseDisplay(
              id: 'e',
              description: 'Wocheneinkauf',
              amount: 54.6,
              baseAmount: 54.6,
              fxRate: 1,
              baseCurrency: currency,
              payer: 'Jonas',
              currency: currency,
              category: 'groceries',
              date: DateTime(2026, 1, 2),
              createdAt: DateTime(2026, 1, 2),
              myNetMinor: net,
            ),
          )!;
          expect(widths.asMeasured, widths.asWritten,
              reason: '$net $currency in $language');
        }
      }
    });
  }

  testWidgets('of 800 expenses only the ones that show work out their share',
      (tester) async {
    final asked = <_Asked>{};
    await _pumpRows(tester, 'en', expenses: [
      for (var i = 0; i < 800; i++) _Asked((i.isEven ? -1 : 1) * 1820, asked),
    ]);
    final shown = find.byKey(const ValueKey('expense-row-share')).evaluate();
    expect(shown, isNotEmpty);
    // The rows on the screen and the few a list builds beyond it. The limit
    // only goes down.
    expect(asked.length, lessThanOrEqualTo(24),
        reason: '${asked.length} of 800 were asked, ${shown.length} show');
  });

  testWidgets('a share that fits stays beside the words, however large the sum',
      (tester) async {
    Future<bool> beside(int net) async {
      await _pumpRows(tester, 'en',
          expenses: [_Asked(net, {}, base: 9876543210.12)]);
      final share = find.byKey(const ValueKey('expense-row-share'));
      final words = find.text('Wocheneinkauf');
      return tester.getRect(share).left > tester.getRect(words).left + 60;
    }

    expect(await beside(-1820), isTrue);
    expect(await beside(-987654321012), isFalse);
  });

  testWidgets('800 expenses are measured by shape, and once', (tester) async {
    List<ExpenseDisplay> history() => [
          for (var i = 0; i < 800; i++)
            _expense('e$i', _categories[i % _categories.length],
                myNet: (i.isEven ? -1 : 1) * (137 + i * 53)),
        ];
    final before = ExpenseTimelineBody.rowsMeasured;
    await _pumpRows(tester, 'de', expenses: history());
    final first = ExpenseTimelineBody.rowsMeasured - before;
    // Four categories and a handful of amount lengths, each way. The limit
    // only goes down.
    expect(first, lessThanOrEqualTo(16),
        reason: 'the timeline laid out $first lines to measure 800 rows');
    // The same history read again (a refresh, a tab switch, a tick elsewhere).
    await _pumpRows(tester, 'de', expenses: history());
    expect(ExpenseTimelineBody.rowsMeasured - before, first,
        reason: 'a rebuild measured the rows again');
  });
}
