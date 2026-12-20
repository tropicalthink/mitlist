import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/moments/moments_page.dart';
import 'package:mitlist/moments/pieces/ink_check.dart';
import 'package:mitlist/theme/theme.dart';

Future<void> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    child: MaterialApp(
      theme: MitlistTheme.light,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const MomentsPage(),
    ),
  ));
  await tester.pump(const Duration(seconds: 2));
}

void main() {
  testWidgets(
      'the moments page plays every piece at each tempo, light and '
      'dark, with and without motion', (tester) async {
    await _open(tester);
    for (final tempo in ['Slow', 'Normal', 'Sprint']) {
      await tester.tap(find.text(tempo));
      await tester.pump();
      await tester.tap(find.text('Play again'));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull, reason: tempo);
    }
    await tester.tap(find.text('Dark'));
    await tester.pump();
    await tester.tap(find.text('Reduced motion'));
    await tester.pump();
    await tester.tap(find.text('Play again'));
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
    expect(find.byType(InkCheck), findsWidgets);
  });
}
