import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/widgets/pinwall/pinwall_composer.dart';

// A note holds 2000 characters, as the note editor and the server count them.
// The composer took any length, cleared on pin, and the server refused the
// note: it was lost.
void main() {
  testWidgets('the composer stops a note at 2000 characters', (tester) async {
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: Padding(
            padding: EdgeInsets.only(top: 40),
            child: PinwallComposer(
              groupId: '11111111-1111-1111-1111-111111111111',
              me: null,
            ),
          ),
        ),
      ),
    ));
    await tester.pump();

    final field = find.byType(TextField).first;
    await tester.enterText(field, 'ä' * 2100);
    await tester.pump();

    expect(tester.widget<TextField>(field).controller!.text, 'ä' * 2000);
  });
}
