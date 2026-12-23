import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/notification_provider.dart';
import 'package:mitlist/widgets/app_icon.dart';
import 'package:mitlist/widgets/shell_trailing_actions.dart';

void main() {
  // At 200% text the red number was as large as the bell and hid it.
  testWidgets('the unread number leaves the bell visible with large text',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        unreadNotificationCountProvider.overrideWith((ref) async => 5),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Builder(
            builder: (context) => Scaffold(
              appBar: AppBar(actions: shellTrailingActions(context)),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final bell = tester.getSize(
        find.byWidgetPredicate((w) => w is AppIcon && w.name == 'bellOutline'));
    final number = tester.getSize(find.text('5'));
    expect(number.height, lessThan(bell.height));
  });
}
