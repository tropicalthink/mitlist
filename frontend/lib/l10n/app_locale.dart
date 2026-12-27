import 'package:flutter/widgets.dart' show Locale, basicLocaleListResolution;

import 'app_localizations.dart';

/// The locale the app shows for the device's preferred [locales] (MaterialApp's
/// `localeListResolutionCallback`): the best shipped match, or English when
/// the device prefers none of the shipped languages. Flutter's own fallback is
/// the first supported locale, which gen-l10n sorts alphabetically: German.
Locale resolveAppLocale(List<Locale>? locales, Iterable<Locale> supported) {
  final shipped = {for (final locale in supported) locale.languageCode};
  final speaksOne =
      locales?.any((locale) => shipped.contains(locale.languageCode)) ?? false;
  if (!speaksOne) return const Locale('en');
  return basicLocaleListResolution(locales, supported);
}

/// The language the app is showing: the one picked under You, or else the
/// device language resolved by [resolveAppLocale].
String effectiveLanguageCode(Locale? chosen, List<Locale> deviceLocales) {
  if (chosen != null) return chosen.languageCode;
  return resolveAppLocale(deviceLocales, AppLocalizations.supportedLocales)
      .languageCode;
}
