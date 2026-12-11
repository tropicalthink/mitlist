import 'dart:ui' show Locale;

import 'package:intl/intl.dart';

/// Currencies a new household can start in (the currency picker's list).
const _supported = {
  'USD',
  'EUR',
  'GBP',
  'JPY',
  'CAD',
  'AUD',
  'CHF',
  'SEK',
  'NOK',
  'DKK',
  'PLN',
  'CZK',
  'HUF',
};

/// The currency a new household most likely uses, from the device's locale.
///
/// It takes the device's region ("en_GB" is pounds, "de_CH" francs), not the
/// app's language: the app resolves to a bare language ("en", "de"), which
/// put every English speaker outside the US in dollars. USD when the region
/// is unknown or its currency is not offered.
String guessHouseholdCurrency(Locale device) {
  final country = device.countryCode;
  if (country == null || country.isEmpty) return 'USD';
  try {
    final code = NumberFormat.simpleCurrency(
      locale: '${device.languageCode}_$country',
    ).currencyName;
    if (code != null && _supported.contains(code)) return code;
  } catch (_) {}
  return 'USD';
}
