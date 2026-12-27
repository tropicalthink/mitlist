import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/l10n/web/language_de.dart' as de;
import 'package:mitlist/l10n/web/language_en.dart' as en;
import 'package:mitlist/l10n/web/language_es.dart' as es;
import 'package:mitlist/l10n/web/language_fr.dart' as fr;
import 'package:mitlist/l10n/web/language_nl.dart' as nl;
import 'package:mitlist/l10n/web/web_language.dart';
import 'package:mitlist/l10n/web/words_de.dart' as words_de;
import 'package:mitlist/l10n/web/words_en.dart' as words_en;
import 'package:mitlist/l10n/web/words_es.dart' as words_es;
import 'package:mitlist/l10n/web/words_fr.dart' as words_fr;
import 'package:mitlist/l10n/web/words_nl.dart' as words_nl;

/// A browser loads one language file instead of flutter_localizations' tables
/// (lib/l10n/app_language.dart). What it says has to be the same.
void main() {
  final day = DateTime(2026, 3, 4, 9, 5, 7);

  List<String> materialSays(MaterialLocalizations m) => [
        m.formatFullDate(day),
        m.formatMediumDate(day),
        m.formatShortDate(day),
        m.formatCompactDate(day),
        m.formatShortMonthDay(day),
        m.formatMonthYear(day),
        m.formatYear(day),
        m.formatDecimal(1234567),
        m.formatTimeOfDay(const TimeOfDay(hour: 21, minute: 4)),
        '${m.firstDayOfWeekIndex}',
        ...m.narrowWeekdays,
        m.cancelButtonLabel,
        m.pasteButtonLabel,
        m.backButtonTooltip,
        m.modalBarrierDismissLabel,
        m.selectedRowCountTitle(3),
      ];

  List<String> cupertinoSays(CupertinoLocalizations c) => [
        c.datePickerYear(2026),
        c.datePickerMonth(3),
        c.datePickerDayOfMonth(4, 3),
        c.datePickerMediumDate(day),
        c.datePickerHour(9),
        c.datePickerMinute(5),
        c.timerPickerSecond(7),
        c.cutButtonLabel,
        c.modalBarrierDismissLabel,
      ];

  List<String> intlSays(String code) => [
        for (final format in [
          DateFormat.yMMMMEEEEd(code),
          DateFormat.MMMd(code),
          DateFormat.E(code),
          DateFormat.EEEE(code),
          DateFormat.Hm(code),
          DateFormat.jm(code),
          DateFormat.MMMM(code),
          DateFormat.yMd(code),
          DateFormat('d. MMM', code),
        ])
          format.format(day),
      ];

  // Flutter's own first: the date names are kept once per run, and these
  // tests would otherwise compare the web files with themselves.
  final flutterSays = <String, List<String>>{};
  setUpAll(() async {
    for (final locale in AppLocalizations.supportedLocales) {
      flutterSays[locale.languageCode] = [
        ...materialSays(
            await GlobalMaterialLocalizations.delegate.load(locale)),
        ...cupertinoSays(
            await GlobalCupertinoLocalizations.delegate.load(locale)),
        ...intlSays(locale.languageCode),
      ];
    }
  });

  final web = <String, WebLanguage Function()>{
    'de': () => de.language,
    'en': () => en.language,
    'es': () => es.language,
    'fr': () => fr.language,
    'nl': () => nl.language,
  };

  test('every language of the app has a web file', () {
    expect(web.keys.toSet(),
        {for (final l in AppLocalizations.supportedLocales) l.languageCode});
  });

  test('its words come in a file of their own', () {
    expect({
      'de': words_de.words.localeName,
      'en': words_en.words.localeName,
      'es': words_es.words.localeName,
      'fr': words_fr.words.localeName,
      'nl': words_nl.words.localeName,
    }, {
      for (final code in web.keys) code: code
    });
  });

  for (final MapEntry(key: code, value: language) in web.entries) {
    test('$code says in a browser what it says on a phone', () {
      final l = language();
      expect([
        ...materialSays(l.material),
        ...cupertinoSays(l.cupertino),
        ...intlSays(code),
      ], flutterSays[code]);
      expect(l.widgets.textDirection, TextDirection.ltr);
    });
  }
}
