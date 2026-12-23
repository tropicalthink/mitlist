// The word layer on the gold sets the old one was held to.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/words/words.dart';
import 'package:mitlist/utils/item_glyph.dart' show foldItemWords;

import 'bar.dart' show forms;

Iterable<Map<String, dynamic>> rows(String name) => File('test/fixtures/$name')
    .readAsLinesSync()
    .where((l) => l.trim().isNotEmpty && !l.startsWith('#'))
    .map((l) => jsonDecode(l) as Map<String, dynamic>);

void main() {
  final words = Words.parse(File('assets/words/names.tsv').readAsStringSync(),
      File('assets/words/model.bin').readAsBytesSync().buffer.asByteData());
  final show = int.parse(Platform.environment['GOLD_MISSES'] ?? '0');

  for (final set in ['resolution_gold.jsonl', 'resolution_gold_intl.jsonl']) {
    test(set, () {
      final n = <String, int>{},
          linked = <String, int>{},
          top = <String, int>{};
      final wrong = <String>[], missed = <String>[];
      for (final r in rows(set)) {
        final split = r['split'] as String? ?? 'all';
        final lang = r['lang'] as String? ?? 'en';
        final accept = (r['accept'] as List).cast<String>();
        final text = r['text'] as String;
        final got = words.read(text, lang: lang).thing?.id;
        final offered = words.suggest(text, lang: lang, limit: 3);
        final holdout = split == 'holdout';
        if (accept.isEmpty) {
          if (got != null) wrong.add('NOT GROCERY $text -> $got');
          continue;
        }
        n[split] = (n[split] ?? 0) + 1;
        if (got != null && accept.contains(got)) {
          linked[split] = (linked[split] ?? 0) + 1;
        } else if (got != null) {
          wrong.add(holdout ? '(holdout)' : '$text -> $got want $accept');
        } else if (!holdout) {
          missed.add('$text want $accept');
        }
        if (offered.isNotEmpty && accept.contains(offered.first.thing.id)) {
          top[split] = (top[split] ?? 0) + 1;
        }
      }
      for (final split in n.keys) {
        print('$set $split: linked ${linked[split]}/${n[split]}, '
            'top ${top[split]}/${n[split]}');
      }
      print('wrong ${wrong.length}: ${wrong.take(show).join('; ')}');
      print('missed ${missed.length}: ${missed.take(show).join('; ')}');
    });
  }

  for (final set in ['add_line_words.jsonl', 'add_line_recipe_words.jsonl']) {
    test(set, () {
      final n = <String, int>{};
      final three = <String, int>{}, first = <String, int>{};
      final keys = <String, int>{};
      final misses = <String>[];
      for (final r in rows(set)) {
        final split = r['split'] as String, lang = r['lang'] as String;
        final typed = r['typed'] as String;
        final accept = {
          for (final a in r['accept'] as List) foldItemWords(a as String)
        };
        final wanted = {for (final a in accept) ...forms(a)};
        bool means(WordMatch m) => [m.name, ...m.thing.names(lang)]
            .any((n) => forms(n).any(wanted.contains));
        int? found;
        for (var i = 1; i <= typed.length && found == null; i++) {
          if (words
              .suggest(typed.substring(0, i), lang: lang, limit: 4)
              .any(means)) {
            found = i;
          }
        }
        n[split] = (n[split] ?? 0) + 1;
        keys[split] = (keys[split] ?? 0) + (found ?? typed.length) + 1;
        if (found != null && found <= 3) three[split] = (three[split] ?? 0) + 1;
        final whole = words.suggest(typed, lang: lang, limit: 4);
        if (whole.isNotEmpty && means(whole.first)) {
          first[split] = (first[split] ?? 0) + 1;
        } else if (split == 'tune') {
          misses.add('$lang $typed: ${whole.map((m) => m.name).join(', ')}');
        }
      }
      for (final split in n.keys) {
        final all = n[split]!;
        String part(Map<String, int> of) =>
            ((of[split] ?? 0) / all).toStringAsFixed(3);
        print('$set $split: within 3 ${part(three)}, first ${part(first)}, '
            'keys ${(keys[split]! / all).toStringAsFixed(2)} ($all)');
      }
      print('missed ${misses.length}: ${misses.take(show).join('; ')}');
    });
  }
}
