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
import 'package:mitlist/widgets/intl_locale_scope.dart';

// Money rows in every language, with the real fonts: the space a language
// puts between a number and its currency ("18,20 €", "€ 18,20") stays a
// narrow space, not a whole monospace cell; and in German on a 360 dp phone,
// from 100 % to 200 % text, nothing a row says is cut.

Future<void> _loadFonts() async {
  for (final (family, file) in const [
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('Inter', 'assets/fonts/InterVariable.ttf'),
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
          onLoadMore: () {},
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

  for (final scale in const [1.0, 1.3, 2.0]) {
    testWidgets(
        'German, 360 dp, ${(scale * 100).round()} % text: no amount, day or share is cut',
        (tester) async {
      await _pumpRows(tester, 'de', scale: scale, expenses: [
        _expense('a', 'groceries'),
        _expense('b', 'dining', myNet: 104478),
        _expense('c', 'utilities', myNet: -104478),
      ]);
      for (final p
          in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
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

  testWidgets('a huge sum shrinks and keeps the row', (tester) async {
    await _pumpRows(tester, 'en',
        expenses: [_Asked(-987654321012, {}, base: 9876543210.12)]);
    final share =
        tester.getRect(find.byKey(const ValueKey('expense-row-share')));
    final words = tester.getRect(find.text('Wocheneinkauf'));
    expect(share.left, greaterThan(words.left));
    expect(tester.takeException(), isNull);
  });
}
