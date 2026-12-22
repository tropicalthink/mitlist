import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/app_bottom_sheet.dart';
import 'package:mitlist/widgets/app_dialog.dart';

// Opening a sheet or a dialog dims the page behind it, in the dark theme too:
// there the barrier used to be the cream ink, which lit the whole page up.
void main() {
  for (final (name, theme) in [
    ('light', MitlistTheme.light),
    ('dark', MitlistTheme.dark),
  ]) {
    testWidgets('sheets and dialogs dim the page ($name)', (tester) async {
      late BuildContext page;
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: Builder(builder: (context) {
          page = context;
          return const SizedBox();
        })),
      ));
      double barrier() => tester
          .widgetList<ModalBarrier>(find.byType(ModalBarrier))
          .map((b) => b.color)
          .whereType<Color>()
          .where((c) => c.a > 0)
          .last
          .computeLuminance();

      unawaited(showAppBottomSheet<void>(
          context: page, title: 'Sheet', body: const Text('body')));
      await tester.pumpAndSettle();
      expect(barrier(), lessThan(0.05));
      Navigator.of(page, rootNavigator: true).pop();
      await tester.pumpAndSettle();

      unawaited(showAppDialog<void>(
          context: page, title: 'Dialog', body: const Text('body')));
      await tester.pumpAndSettle();
      expect(barrier(), lessThan(0.05));
    });
  }
}
