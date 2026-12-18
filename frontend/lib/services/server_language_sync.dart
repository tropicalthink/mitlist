import 'package:flutter/widgets.dart' show Locale, basicLocaleListResolution;

import '../l10n/app_localizations.dart';
import '../models/auth_models.dart';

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

/// Preference key holding the last `<userId>:<language>` this device queued
/// for the server.
const kQueuedServerLanguageKey = 'server_language_queued';

/// Decides whether the app's language (and the device's [timeZone], which
/// households nobody gave a zone follow) must be queued for the server, which
/// writes email in that language. Returns the marker to remember once queued,
/// or null when there is nothing to do: no known account yet, or this exact
/// language and zone already queued for this account. Guests count too: a
/// guest started on the first launch (D-79) gets notifications and household
/// days in them. Works from local state only, so it answers offline; the outbox
/// delivers the change.
String? languageToQueueMarker({
  required String language,
  required User? me,
  required String? lastQueued,
  String? timeZone,
}) {
  if (me == null) return null;
  final marker =
      timeZone == null ? '${me.id}:$language' : '${me.id}:$language:$timeZone';
  return marker == lastQueued ? null : marker;
}
