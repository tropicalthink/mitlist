// Writes lib/l10n/web/dates_<language>.dart: the month and day names of the
// app's five languages, copied from flutter_localizations, whose own table
// holds more than a hundred languages in one map. The web build loads one
// language (lib/l10n/app_language_deferred.dart). Run after a Flutter upgrade:
//
//   dart run tool/gen_web_languages.dart && dart format lib/l10n/web
//
// test/l10n/web_languages_test.dart fails when they no longer match.
import 'dart:convert';
import 'dart:io';

// ignore: implementation_imports
import 'package:flutter_localizations/src/l10n/generated_date_localizations.dart';

String _list(List<String> values) =>
    'const [${values.map((v) => _text(v)).join(', ')}]';

String _text(String v) =>
    "'${v.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$')}'";

void main() {
  Directory('lib/l10n/web').createSync(recursive: true);
  for (final language in ['de', 'en', 'es', 'fr', 'nl']) {
    final fields = dateSymbols[language]!.serializeToMap();
    final out = StringBuffer()
      ..writeln('// Written by tool/gen_web_languages.dart. Do not edit.')
      ..writeln("import 'package:intl/date_symbols.dart';")
      ..writeln()
      ..writeln('final dateSymbols = DateSymbols(');
    fields.forEach((name, value) {
      final written = switch (value) {
        null => 'null',
        final String s => _text(s),
        final int n => '$n',
        final List<dynamic> l when l.isNotEmpty && l.first is int =>
          'const ${jsonEncode(l)}',
        final List<dynamic> l => _list(l.cast<String>()),
        _ => throw StateError('$language $name: $value'),
      };
      if (value != null) out.writeln('  $name: $written,');
    });
    out
      ..writeln(');')
      ..writeln()
      ..writeln('const datePatterns = {');
    datePatterns[language]!.forEach((k, v) {
      out.writeln('  ${_text(k)}: ${_text(v)},');
    });
    out.writeln('};');
    File('lib/l10n/web/dates_$language.dart').writeAsStringSync('$out');
  }
}
