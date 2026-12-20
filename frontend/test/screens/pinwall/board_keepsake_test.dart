import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/moments/memory/keepsakes.dart';
import 'package:mitlist/moments/pieces/keepsake_note.dart';
import 'package:mitlist/providers/keepsake_provider.dart';
import 'package:mitlist/screens/pinwall/pinwall_board_keepsake.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/a11y.dart';

// Plan 072, tier 4: the board keeps the household's keepsake. It pins in the
// first time this phone sees it, is simply there after, and comes down for
// good with its own button.

const _groupId = 'g';

final _month = KeepsakeFact(
  id: 'month:g',
  kind: KeepsakeKind.householdMonth,
  at: DateTime(2026, 12, 18),
  title: 'Linden Street',
);

Future<void> _pump(WidgetTester tester,
    {bool reduced = false,
    ThemeMode mode = ThemeMode.light,
    Locale? locale}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      boardKeepsakeProvider(_groupId).overrideWith((ref) async {
        final prefs = await SharedPreferences.getInstance();
        final removed =
            prefs.getStringList(keepsakeRemovedKey(_groupId)) ?? const [];
        return removed.contains(_month.id) ? null : _month;
      }),
    ],
    child: MaterialApp(
      theme: MitlistTheme.light,
      darkTheme: MitlistTheme.dark,
      themeMode: mode,
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: const Scaffold(
          body: Center(child: BoardKeepsake(groupId: _groupId, width: 220)),
        ),
      ),
    ),
  ));
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final (name, reduced, mode) in [
    ('light', false, ThemeMode.light),
    ('dark', false, ThemeMode.dark),
    ('reduced motion', true, ThemeMode.light),
  ]) {
    testWidgets('pinned in on first sight, there after ($name)',
        (tester) async {
      await _pump(tester, reduced: reduced, mode: mode);
      expect(find.text('One month here.'), findsOneWidget);
      expect(find.text('Linden Street'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(keepsakeSeenKey(_groupId)), [_month.id]);
      await tester.pump(const Duration(seconds: 2));
      expect(tester.binding.hasScheduledFrame, isFalse,
          reason: 'a keepsake at rest costs nothing');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('taken down, it stays down', (tester) async {
    await _pump(tester);
    await tester.tap(find.byTooltip('Take it down'));
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(KeepsakeNote), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList(keepsakeRemovedKey(_groupId)), [_month.id]);

    await tester.pumpWidget(const SizedBox());
    await _pump(tester);
    expect(find.byType(KeepsakeNote), findsNothing);
  });

  testWidgets('German, 360 wide, large text: the note fits', (tester) async {
    useSmallPhone(tester);
    await _pump(tester, locale: const Locale('de'));
    expect(find.text('Seit einem Monat hier.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
