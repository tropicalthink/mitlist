import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_custom.dart';
import 'package:intl/date_symbols.dart';
import 'package:intl/intl.dart';

import '../first/first_words.dart';

typedef MaterialWords = MaterialLocalizations Function({
  required DateFormat fullYearFormat,
  required DateFormat compactDateFormat,
  required DateFormat shortDateFormat,
  required DateFormat mediumDateFormat,
  required DateFormat longDateFormat,
  required DateFormat yearMonthFormat,
  required DateFormat shortMonthDayFormat,
  required NumberFormat decimalFormat,
  required NumberFormat twoDigitZeroPaddedFormat,
});

typedef CupertinoWords = CupertinoLocalizations Function({
  required DateFormat fullYearFormat,
  required DateFormat dayFormat,
  required DateFormat mediumDateFormat,
  required DateFormat singleDigitHourFormat,
  required DateFormat singleDigitMinuteFormat,
  required DateFormat doubleDigitMinuteFormat,
  required DateFormat singleDigitSecondFormat,
  required NumberFormat decimalFormat,
  required DateFormat weekdayFormat,
});

/// What the first list says in one language: its own words, Flutter's, and the
/// names of days and months. The rest of the app's words are a file of their
/// own (words_de.dart and so on). The formats are the ones the delegates of
/// flutter_localizations build (test/l10n/web_languages_test.dart compares).
class WebLanguage {
  WebLanguage({
    required String code,
    required this.first,
    required MaterialWords material,
    required CupertinoWords cupertino,
    required this.widgets,
    required DateSymbols dateSymbols,
    required Map<String, String> datePatterns,
  }) {
    initializeDateFormattingCustom(
      locale: code,
      symbols: dateSymbols,
      patterns: datePatterns,
    );
    this.material = material(
      fullYearFormat: DateFormat.y(code),
      compactDateFormat: DateFormat.yMd(code),
      shortDateFormat: DateFormat.yMMMd(code),
      mediumDateFormat: DateFormat.MMMEd(code),
      longDateFormat: DateFormat.yMMMMEEEEd(code),
      yearMonthFormat: DateFormat.yMMMM(code),
      shortMonthDayFormat: DateFormat.MMMd(code),
      decimalFormat: NumberFormat.decimalPattern(code),
      twoDigitZeroPaddedFormat: NumberFormat('00', code),
    );
    this.cupertino = cupertino(
      fullYearFormat: DateFormat.y(code),
      dayFormat: DateFormat.d(code),
      weekdayFormat: DateFormat.E(code),
      mediumDateFormat: DateFormat.MMMEd(code),
      singleDigitHourFormat: DateFormat('HH', code),
      singleDigitMinuteFormat: DateFormat.m(code),
      doubleDigitMinuteFormat: DateFormat('mm', code),
      singleDigitSecondFormat: DateFormat.s(code),
      decimalFormat: NumberFormat.decimalPattern(code),
    );
  }

  final FirstWords first;
  final WidgetsLocalizations widgets;
  late final MaterialLocalizations material;
  late final CupertinoLocalizations cupertino;
}
