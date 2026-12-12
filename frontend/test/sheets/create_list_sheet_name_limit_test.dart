import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/sheets/create_list_sheet.dart';

void main() {
  // The server takes a list name of at most 100 runes; the new-list field
  // counted letters as drawn, so a name of emoji with skin tones passed it,
  // was refused and never synced.
  testWidgets('a new list name stops at 100 runes', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [cachedGroupsProvider.overrideWith((ref) async => const [])],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: CreateListSheet()),
      ),
    ));
    await tester.pump();

    // Each is one letter on screen and two runes.
    await tester.enterText(find.byType(TextField), '👍🏽' * 80);
    await tester.pump();

    final text =
        tester.widget<TextField>(find.byType(TextField)).controller!.text;
    expect(text.runes.length, 100);
  });
}
