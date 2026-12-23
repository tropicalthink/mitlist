import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../services/device_time_zone.dart';
import 'app_dropdown.dart';

/// The currencies [AppCurrencyDropdown] offers.
const supportedCurrencies = {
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

/// The currency a new household starts in, for an app shown in
/// [appLanguage]: the money of the country of the device's first locale in
/// that language ("en_DE" is euros). A locale in that language without a
/// country ("de" in a German browser) is the language's money, where it has
/// one; else the first locale that names a country decides. A country whose
/// money the dropdown does not offer, and English alone, start in US dollars,
/// unless the device's clock says it lives with another money: many phones and
/// browsers in Europe are set to American English.
String deviceCurrency(String appLanguage) {
  final money = _localeCurrency(appLanguage);
  return money == 'USD' ? _zoneCurrency(lastDeviceTimeZone) ?? money : money;
}

String _localeCurrency(String appLanguage) {
  final locales = WidgetsBinding.instance.platformDispatcher.locales;
  String? countryOf(Locale locale) {
    final country = locale.countryCode ?? '';
    return country.isEmpty ? null : country.toUpperCase();
  }

  final own = locales.where((l) => l.languageCode == appLanguage).firstOrNull;
  final ownCountry = own == null ? null : countryOf(own);
  if (ownCountry != null) return _countryCurrency[ownCountry] ?? 'USD';
  final languageMoney = _languageCurrency[appLanguage];
  if (own != null && languageMoney != null) return languageMoney;
  final country = locales.map(countryOf).nonNulls.firstOrNull;
  if (country != null) return _countryCurrency[country] ?? 'USD';
  return languageMoney ?? 'USD';
}

/// The countries that pay in each currency the dropdown offers.
const _currencyCountries = {
  // The euro area, and the places that use the euro without being in it.
  'EUR': 'AT BE BG CY DE EE ES FI FR GR HR IE IT LT LU LV MT NL PT SI SK '
      'AD MC SM VA ME XK GF GP MQ RE YT PM BL MF AX',
  'GBP': 'GB IM JE GG',
  'CHF': 'CH LI',
  'SEK': 'SE',
  'NOK': 'NO SJ',
  'DKK': 'DK FO GL',
  'PLN': 'PL',
  'CZK': 'CZ',
  'HUF': 'HU',
  'JPY': 'JP',
  'CAD': 'CA',
  'AUD': 'AU NR KI TV CX CC NF',
  'USD': 'US PR GU VI AS MP UM EC SV PA TL MH FM PW',
};

final _countryCurrency = {
  for (final MapEntry(key: currency, value: countries)
      in _currencyCountries.entries)
    for (final country in countries.split(' ')) country: currency,
};

/// The time zones of [_currencyCountries], without the US dollar's.
const _currencyZones = {
  'EUR': 'Europe/Amsterdam Europe/Andorra Europe/Athens Europe/Berlin '
      'Europe/Bratislava Europe/Brussels Europe/Busingen Europe/Dublin '
      'Europe/Helsinki Europe/Lisbon Europe/Ljubljana Europe/Luxembourg '
      'Europe/Madrid Europe/Malta Europe/Mariehamn Europe/Monaco '
      'Europe/Paris Europe/Podgorica Europe/Riga Europe/Rome '
      'Europe/San_Marino Europe/Sofia Europe/Tallinn Europe/Vatican '
      'Europe/Vienna Europe/Vilnius Europe/Zagreb Asia/Nicosia '
      'Asia/Famagusta Africa/Ceuta Atlantic/Azores Atlantic/Canary '
      'Atlantic/Madeira',
  'GBP': 'Europe/London Europe/Belfast Europe/Guernsey Europe/Isle_of_Man '
      'Europe/Jersey',
  'CHF': 'Europe/Zurich Europe/Vaduz',
  'SEK': 'Europe/Stockholm',
  'NOK': 'Europe/Oslo Arctic/Longyearbyen',
  'DKK': 'Europe/Copenhagen Atlantic/Faroe America/Nuuk',
  'PLN': 'Europe/Warsaw',
  'CZK': 'Europe/Prague',
  'HUF': 'Europe/Budapest',
  'JPY': 'Asia/Tokyo',
  'CAD': 'America/Edmonton America/Halifax America/Moncton America/Montreal '
      'America/Regina America/St_Johns America/Toronto America/Vancouver '
      'America/Whitehorse America/Winnipeg',
};

String? _zoneCurrency(String? zone) {
  if (zone == null) return null;
  if (zone.startsWith('Australia/')) return 'AUD';
  for (final MapEntry(key: currency, value: zones) in _currencyZones.entries) {
    if (zones.split(' ').contains(zone)) return currency;
  }
  return null;
}

/// The money of an app language spoken mostly in one currency, for a device
/// that names no country in it.
const _languageCurrency = {
  'de': 'EUR',
  'fr': 'EUR',
  'es': 'EUR',
  'nl': 'EUR',
};

List<DropdownMenuItem<String>> currencyDropdownItems(AppLocalizations l10n) =>
    <DropdownMenuItem<String>>[
      DropdownMenuItem(value: 'USD', child: Text(l10n.currencyUsd)),
      DropdownMenuItem(value: 'EUR', child: Text(l10n.currencyEur)),
      DropdownMenuItem(value: 'GBP', child: Text(l10n.currencyGbp)),
      DropdownMenuItem(value: 'JPY', child: Text(l10n.currencyJpy)),
      DropdownMenuItem(value: 'CAD', child: Text(l10n.currencyCad)),
      DropdownMenuItem(value: 'AUD', child: Text(l10n.currencyAud)),
      DropdownMenuItem(value: 'CHF', child: Text(l10n.currencyChf)),
      DropdownMenuItem(value: 'SEK', child: Text(l10n.currencySek)),
      DropdownMenuItem(value: 'NOK', child: Text(l10n.currencyNok)),
      DropdownMenuItem(value: 'DKK', child: Text(l10n.currencyDkk)),
      DropdownMenuItem(value: 'PLN', child: Text(l10n.currencyPln)),
      DropdownMenuItem(value: 'CZK', child: Text(l10n.currencyCzk)),
      DropdownMenuItem(value: 'HUF', child: Text(l10n.currencyHuf)),
    ];

class AppCurrencyDropdown extends StatelessWidget {
  final String value;
  final ValueChanged<String?>? onChanged;

  const AppCurrencyDropdown({
    super.key,
    required this.value,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AppDropdown<String>(
      label: l10n.currencyDropdownLabel,
      value: value,
      items: currencyDropdownItems(l10n),
      onChanged: onChanged,
    );
  }
}
