import 'dart:convert';
import 'dart:io';

import 'package:intl/intl.dart' show DateFormat;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Finds English on a screen shown in another language (plans/068): a whole
/// string that is one of the app's English messages whose translation reads
/// differently, money written the English way ("€3.00") and English month or
/// weekday names.
class EnglishLeaks {
  EnglishLeaks(this.language, {this.content = const {}}) {
    final en = _arb('en');
    final other = _arb(language);
    // A word the language itself uses ("Agenda" in Dutch) is not a leak.
    final own = other.values.toSet();
    for (final entry in en.entries) {
      final translated = other[entry.key];
      if (translated == null || translated == entry.value) continue;
      if (own.contains(entry.value)) continue;
      for (final pattern in _variants(entry.value)) {
        // Too little English of its own (only placeholders, one short
        // word beside one) would match household words or the language's own.
        final literal = pattern.replaceAll('(.+?)', '').replaceAll(r'\', '');
        final words = RegExp(r'[A-Za-z]{2,}').allMatches(literal).length;
        final exact = !pattern.contains('(.+?)');
        if (words >= 2 ||
            (exact && RegExp(r'[A-Za-z]{4,}').hasMatch(literal))) {
          _messages.add((entry.key, RegExp('^$pattern\$')));
        }
      }
    }
  }

  final String language;

  /// The household's own words (names, items), which stay as typed.
  final Set<String> content;

  final _messages = <(String, RegExp)>[];

  late final _ownMonths = {
    for (final month in DateFormat(null, language).dateSymbols.MONTHS)
      month.toLowerCase(),
  };

  static final _englishMoney =
      RegExp(r'[€£\$]\s?\d{1,3}(,\d{3})*\.\d{2}(?!\d)');
  static final _englishDates = RegExp(
      r'\b(January|February|March|June|July|October|December|Monday|Tuesday|'
      r'Wednesday|Thursday|Friday|Saturday|Sunday|Today|Yesterday|Tomorrow)\b');

  /// Every English leak in [strings], as "text  <- why".
  List<String> find(Iterable<String> strings) {
    final leaks = <String>[];
    for (final raw in strings) {
      final text = raw.trim();
      if (text.isEmpty || content.contains(text)) continue;
      // "December" over a month is Dutch, too.
      if (_ownMonths.contains(text.toLowerCase())) continue;
      for (final (key, re) in _messages) {
        if (re.hasMatch(text)) {
          leaks.add('"$text"  <- English $key');
          break;
        }
      }
      var own = text;
      for (final c in content) {
        own = own.replaceAll(c, '');
      }
      if (_englishMoney.hasMatch(own)) leaks.add('"$text"  <- English money');
      if (_englishDates.hasMatch(own)) leaks.add('"$text"  <- English date');
    }
    return leaks;
  }

  static Map<String, String> _arb(String language) {
    final json =
        jsonDecode(File('lib/l10n/app_$language.arb').readAsStringSync())
            as Map<String, dynamic>;
    return {
      for (final e in json.entries)
        if (!e.key.startsWith('@') && e.value is String) e.key: e.value,
    };
  }

  /// Regex sources for what [message] can read as: one per plural or select
  /// branch, placeholders as `(.+?)`.
  static List<String> _variants(String message) {
    final m =
        RegExp(r'^\{\s*\w+\s*,\s*(plural|select)\s*,(.*)\}$', dotAll: true)
            .firstMatch(message.trim());
    if (m == null) return [_pattern(message)];
    final body = m.group(2)!;
    final out = <String>[];
    var i = 0;
    while (i < body.length) {
      final open = body.indexOf('{', i);
      if (open < 0) break;
      var depth = 0;
      var j = open;
      for (; j < body.length; j++) {
        if (body[j] == '{') depth++;
        if (body[j] == '}') {
          depth--;
          if (depth == 0) break;
        }
      }
      out.addAll(_variants(body.substring(open + 1, j).replaceAll('#', '{n}')));
      i = j + 1;
    }
    return out;
  }

  static String _pattern(String message) {
    final b = StringBuffer();
    var i = 0;
    while (i < message.length) {
      final c = message[i];
      if (c == '{') {
        var depth = 0;
        var j = i;
        for (; j < message.length; j++) {
          if (message[j] == '{') depth++;
          if (message[j] == '}') {
            depth--;
            if (depth == 0) break;
          }
        }
        b.write('(.+?)');
        i = j + 1;
        continue;
      }
      b.write(RegExp.escape(c));
      i++;
    }
    return b.toString();
  }
}

/// What a person can read or hear on screen now: text, tooltips and
/// screen-reader labels.
Set<String> readableStrings(WidgetTester tester) {
  final out = <String>{};
  for (final e in find.byType(RichText).evaluate()) {
    out.add((e.widget as RichText).text.toPlainText());
  }
  for (final e in find.byType(Tooltip).evaluate()) {
    final message = (e.widget as Tooltip).message;
    if (message != null) out.add(message);
  }
  for (final e in find.byType(Semantics).evaluate()) {
    final p = (e.widget as Semantics).properties;
    for (final s in [p.label, p.hint, p.value, p.tooltip]) {
      if (s != null) out.add(s);
    }
  }
  return out;
}
