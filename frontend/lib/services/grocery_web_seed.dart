import 'dart:convert';

import 'scan/resolution/string_sim.dart';

/// The catalogue as a browser's database takes it: `assets/grocery/seed_web.txt`,
/// written by tool/build_web_seed.dart from seed.json, off_aliases.json and
/// store_aisles.json.
///
/// One line is one insert: a letter for the kind of rows, then their JSON,
/// which SQLite reads itself. Names are normalised here, when the file is
/// made, so the page never takes the catalogue apart (it is 220,000 aliases;
/// doing that on a phone's main thread froze it for ten seconds and more).
///
/// * `I` items: `[id, de, en, fr, es, category, unit]`
/// * `A` aliases: `[item id, source, [[lang, [alias, …]], …]]`
/// * `S` store aisles: `[store id, item id, aisle, order, confidence]`
({String text, int version}) buildWebSeed({
  required Map<String, dynamic> seed,
  required Map<String, dynamic> offAliases,
  required Map<String, dynamic> storeAisles,
}) {
  final items = <Object>[];
  final aliases = <(int, Object)>[];

  void addAliases(
      String id, String source, Map<String, Iterable<String>> byLanguage) {
    final written = <Object>[];
    var count = 0;
    byLanguage.forEach((lang, names) {
      final normalised = {
        for (final name in names)
          if (normaliseText(name) case final n when n.isNotEmpty) n,
      }.toList();
      if (normalised.isEmpty) return;
      count += normalised.length;
      written.add([lang, normalised]);
    });
    if (count > 0) aliases.add((count, [id, source, written]));
  }

  for (final item in (seed['items'] as List).cast<Map<String, dynamic>>()) {
    final id = item['id'] as String;
    String text(String key) => item[key] as String? ?? '';
    items.add([
      id,
      text('name_de'),
      text('name_en'),
      text('name_fr'),
      text('name_es'),
      text('category'),
      text('default_unit'),
    ]);
    addAliases(id, 'seed', {
      for (final lang in ['de', 'en', 'fr', 'es', 'nl'])
        lang: [
          ...(item['aliases_$lang'] as List? ?? const []).cast<String>(),
          text('name_$lang'),
        ],
    });
  }
  (offAliases['items'] as Map<String, dynamic>).forEach((id, byLanguage) {
    addAliases(id, 'off', {
      for (final MapEntry(:key, :value)
          in (byLanguage as Map<String, dynamic>).entries)
        key: (value as List).cast<String>(),
    });
  });
  final aisles = [
    for (final a
        in (storeAisles['aisles'] as List).cast<Map<String, dynamic>>())
      [
        a['store_id'],
        a['canonical_item_id'],
        a['aisle'] ?? '',
        a['sort_order'] ?? 0,
        a['confidence'] ?? 0.5,
      ],
  ];

  final out = StringBuffer();
  void rows(String kind, List<Object> rows, int perLine) {
    for (var i = 0; i < rows.length; i += perLine) {
      final end = i + perLine > rows.length ? rows.length : i + perLine;
      out.writeln('$kind${jsonEncode(rows.sublist(i, end))}');
    }
  }

  rows('I', items, 800);
  rows('S', aisles, 1500);
  // Lines of about [_aliasesPerLine], so no insert holds the database long
  // enough for someone ticking off milk to notice.
  var line = <Object>[];
  var count = 0;
  for (final (n, row) in aliases) {
    line.add(row);
    count += n;
    if (count >= _aliasesPerLine) {
      rows('A', line, line.length);
      line = [];
      count = 0;
    }
  }
  if (line.isNotEmpty) rows('A', line, line.length);

  final text = '$out';
  return (text: text, version: _fingerprint(text));
}

const _aliasesPerLine = 2500;

/// FNV-1a over the text, in the 31 bits every database and browser keeps.
int _fingerprint(String text) {
  var hash = 0x811c9dc5;
  for (final byte in utf8.encode(text)) {
    hash = ((hash ^ byte) * 0x01000193) & 0xFFFFFFFF;
  }
  return hash & 0x7FFFFFFF;
}
