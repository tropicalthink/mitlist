import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:intl/number_symbols.dart';

/// "1,5" in German, "1.5" in English: [value] with at most [maxDecimals]
/// decimals (and at least [minDecimals]), written the way the reader's
/// language writes numbers. [locale] defaults to `Intl.defaultLocale`, which
/// the app keeps on its language (`IntlLocaleScope`). Text a field will read
/// back passes [grouping] false, so "1000" never comes back as "1.000".
String formatDecimal(
  num value, {
  int maxDecimals = 2,
  int minDecimals = 0,
  bool grouping = true,
  String? locale,
}) {
  final format = NumberFormat.decimalPattern(
      Intl.canonicalizedLocale(locale ?? Intl.getCurrentLocale()))
    ..minimumFractionDigits = minDecimals
    ..maximumFractionDigits = maxDecimals;
  if (!grouping) format.turnOffGrouping();
  return format.format(value);
}

/// The device's number symbols. The device locale, not the app language,
/// sets which separator the keyboard offers as the decimal point, so text a
/// person edits in a number field uses these.
NumberSymbols deviceNumberSymbols() {
  try {
    final locale = WidgetsBinding.instance.platformDispatcher.locale;
    return NumberFormat.decimalPattern(locale.toString()).symbols;
  } catch (_) {
    return NumberFormat.decimalPattern('en').symbols;
  }
}

/// [value] with [fractionDigits] decimals and the device's decimal point
/// ("12.50", "12,50"), so a prefilled number reads like one the person types
/// and the field reads it back.
String deviceDecimalText(num value, int fractionDigits) => value
    .toStringAsFixed(fractionDigits)
    .replaceAll('.', deviceNumberSymbols().DECIMAL_SEP);

/// "18,02" for 1802 cents on a German phone: an amount as a money field
/// holds it for editing, with the device's decimal point and no grouping.
/// [decimalSeparator] defaults to the device's.
String amountInputText(int cents, {String? decimalSeparator}) {
  final sign = cents < 0 ? '-' : '';
  final abs = cents.abs();
  final whole = abs ~/ 100;
  final fraction = (abs % 100).toString().padLeft(2, '0');
  final separator = decimalSeparator ?? deviceNumberSymbols().DECIMAL_SEP;
  return '$sign$whole$separator$fraction';
}

/// "1,5 GB" in German, "1,5 Go" in French: a size in decimal units.
String formatBytes(int bytes, {String? locale}) {
  final loc = Intl.canonicalizedLocale(locale ?? Intl.getCurrentLocale());
  // French writes octets.
  final units = loc.startsWith('fr')
      ? const ['o', 'ko', 'Mo', 'Go']
      : const ['B', 'kB', 'MB', 'GB'];
  const steps = [1, 1000, 1000000, 1000000000];
  var i = steps.length - 1;
  while (i > 0 && bytes < steps[i]) {
    i--;
  }
  final value = bytes / steps[i];
  final number = formatDecimal(value, maxDecimals: i >= 2 ? 1 : 0, locale: loc);
  return '$number\u{a0}${units[i]}';
}
