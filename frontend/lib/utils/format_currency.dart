import 'package:intl/intl.dart';

/// One formatter per language, symbol and digits: making one reads the
/// language's patterns, and a screen of amounts asked for hundreds.
final _formats = <(String, String?, int), NumberFormat>{};

/// Formats a minor-unit amount in [currencyCode] the way the reader's language
/// writes money: `€20.00` in English, `20,00 €` in German. [locale] defaults
/// to `Intl.defaultLocale`, which the app keeps in step with its language
/// (`IntlLocaleScope`), so screens and sheets need not pass it.
String formatCurrency(int cents, String currencyCode, {String? locale}) {
  final isNegative = cents < 0;
  final absCents = cents.abs();
  final code = currencyCode.trim().isEmpty ? 'USD' : currencyCode.toUpperCase();
  final digits = currencyDecimalDigits(code);
  final value = absCents / 100;
  final loc = Intl.canonicalizedLocale(locale ?? Intl.getCurrentLocale());
  final prefix = isNegative ? '-' : '';
  if (_postfixCurrencies.contains(code)) {
    final number =
        (_formats[(loc, null, digits)] ??= NumberFormat.decimalPatternDigits(
      locale: loc,
      decimalDigits: digits,
    ))
            .format(value);
    return '$prefix$number ${currencySymbol(code)}';
  }
  final symbol = currencySymbol(code).trim();
  final formatted = (_formats[(loc, symbol, digits)] ??= NumberFormat.currency(
    locale: loc,
    symbol: symbol,
    decimalDigits: digits,
  ))
      .format(value);
  // A letter symbol ("CHF", an unknown code) glued to the number reads as one
  // word: "CHF 12.00", not "CHF12.00".
  final spaced = RegExp(r'^\p{L}{2,}$', unicode: true).hasMatch(symbol)
      ? formatted.replaceFirst(
          RegExp('^${RegExp.escape(symbol)}(?=\\d)'),
          '$symbol\u{a0}',
        )
      : formatted;
  return '$prefix$spaced';
}

/// True when [locale] writes [currencyCode]'s symbol after the number
/// ("3,00 €" in German), so a price field puts it after what is typed.
bool currencySymbolTrails(String currencyCode, {String? locale}) {
  return RegExp(r'^\d')
      .hasMatch(formatCurrency(100, currencyCode, locale: locale));
}

/// How many decimals [currencyCode] is written with: none for yen, won and the
/// other currencies without a minor unit, else two. Amounts are stored in
/// hundredths either way.
int currencyDecimalDigits(String currencyCode) =>
    _zeroDecimalCurrencies.contains(currencyCode.trim().toUpperCase()) ? 0 : 2;

/// Single source of truth for currency glyphs across the app (money screens via
/// [formatCurrency], list screens directly). Unknown codes fall back to the
/// code itself with a trailing space so it reads cleanly as a prefix.
String currencySymbol(String code) {
  switch (code.toUpperCase()) {
    case 'USD':
      return '\$';
    case 'EUR':
      return '\u{20AC}';
    case 'GBP':
      return '\u{00A3}';
    case 'JPY':
      return '\u{00A5}';
    case 'CAD':
      return 'CA\$';
    case 'AUD':
      return 'A\$';
    case 'NZD':
      return 'NZ\$';
    case 'CHF':
      return 'CHF';
    case 'CNY':
      return '\u{00A5}';
    case 'HKD':
      return 'HK\$';
    case 'SGD':
      return 'S\$';
    case 'SEK':
      return 'kr';
    case 'NOK':
      return 'kr';
    case 'DKK':
      return 'kr';
    case 'PLN':
      return 'z\u{0142}';
    case 'CZK':
      return 'K\u{010D}';
    case 'HUF':
      return 'Ft';
    case 'INR':
      return '\u{20B9}';
    case 'BRL':
      return 'R\$';
    case 'MXN':
      return 'MX\$';
    case 'ZAR':
      return 'R';
    case 'KRW':
      return '\u{20A9}';
    case 'TRY':
      return '\u{20BA}';
    default:
      return '$code ';
  }
}

const _postfixCurrencies = {
  'SEK',
  'NOK',
  'DKK',
  'PLN',
  'CZK',
};

const _zeroDecimalCurrencies = {
  'BIF',
  'CLP',
  'DJF',
  'GNF',
  'HUF',
  'ISK',
  'JPY',
  'KMF',
  'KRW',
  'PYG',
  'RWF',
  'UGX',
  'VND',
  'VUV',
  'XAF',
  'XOF',
  'XPF',
};
