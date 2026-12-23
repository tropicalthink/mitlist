import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/services/device_time_zone.dart';
import 'package:mitlist/sheets/create_household_sheet.dart';
import 'package:mitlist/widgets/app_dropdown.dart';

/// A household made from the household switcher starts in the device's own
/// currency, like one made during onboarding.
void main() {
  // English set to Germany ("en_DE") read as dollars, and so did a German
  // browser that lists "de" before "en-US": intl has no currency for a
  // language with a country it does not pair it with, nor for a language
  // alone.
  // The clock corrects only a dollar default: a phone set to American English
  // in Berlin is in euros, while a German one on a trip to New York stays so.
  for (final (device, zone, currency) in [
    (const [Locale('en', 'US')], 'Europe/Berlin', 'EUR'),
    (const [Locale('en')], 'Europe/Zurich', 'CHF'),
    (const [Locale('en', 'US')], 'Australia/Perth', 'AUD'),
    (const [Locale('en', 'US')], 'America/New_York', 'USD'),
    (const [Locale('en', 'US')], 'Asia/Kolkata', 'USD'),
    (const [Locale('de', 'DE')], 'America/New_York', 'EUR'),
    (const [Locale('en', 'GB')], 'Europe/Berlin', 'GBP'),
    (const [Locale('en', 'GB')], null, 'GBP'),
    (const [Locale('de', 'DE')], null, 'EUR'),
    (const [Locale('sv', 'SE')], null, 'SEK'),
    (const [Locale('en', 'US')], null, 'USD'),
    (const [Locale('en', 'DE')], null, 'EUR'),
    (const [Locale('en', 'NL')], null, 'EUR'),
    (const [Locale('de'), Locale('en', 'US'), Locale('en')], null, 'EUR'),
    (const [Locale('fr'), Locale('en')], null, 'EUR'),
    (const [Locale('en')], null, 'USD'),
  ]) {
    testWidgets(
        'a $device device in $zone starts the new household in $currency',
        (tester) async {
      tester.platformDispatcher.localesTestValue = device;
      lastDeviceTimeZone = zone;
      addTearDown(() => lastDeviceTimeZone = null);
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
