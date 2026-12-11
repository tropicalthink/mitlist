import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/sheets/create_household_sheet.dart';
import 'package:mitlist/widgets/app_dropdown.dart';

/// A household made from the household switcher starts in the device's own
/// currency, like one made during onboarding.
void main() {
  // English set to Germany ("en_DE") read as dollars, and so did a German
  // browser that lists "de" before "en-US": intl has no currency for a
  // language with a country it does not pair it with, nor for a language
  // alone.
  for (final (device, currency) in [
    (const [Locale('en', 'GB')], 'GBP'),
    (const [Locale('de', 'DE')], 'EUR'),
    (const [Locale('sv', 'SE')], 'SEK'),
    (const [Locale('en', 'US')], 'USD'),
    (const [Locale('en', 'DE')], 'EUR'),
    (const [Locale('en', 'NL')], 'EUR'),
    (const [Locale('de'), Locale('en', 'US'), Locale('en')], 'EUR'),
    (const [Locale('fr'), Locale('en')], 'EUR'),
    (const [Locale('en')], 'USD'),
  ]) {
    testWidgets('a $device device starts the new household in $currency',
        (tester) async {
      tester.platformDispatcher.localesTestValue = device;
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: CreateHouseholdSheet()),
        ),
      ));
      await tester.pump();

      final dropdown =
          tester.widget<AppDropdown<String>>(find.byType(AppDropdown<String>));
      expect(dropdown.value, currency);
    });
  }
}
