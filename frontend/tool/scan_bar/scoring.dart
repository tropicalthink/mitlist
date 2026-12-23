import 'dart:math' as math;

import 'package:mitlist/services/scan/receipt_parser.dart';

/// One line of a receipt's answer: a product, a discount, a deposit or a tax.
class GoldLine {
  const GoldLine(this.name, this.cents, this.kind, {this.weighed = false});

  factory GoldLine.fromJson(List<dynamic> json) {
    final flags = json.length > 2 ? json[2] as String : '';
    return GoldLine(
      json[0] as String,
      json[1] as int,
      flags.contains('d')
          ? LineKind.discount
          : flags.contains('p')
              ? LineKind.deposit
              : flags.contains('t')
                  ? LineKind.tax
                  : LineKind.item,
      weighed: flags.contains('w'),
    );
  }

  final String name;
  final int cents;
  final LineKind kind;
  final bool weighed;
}

enum LineKind { item, discount, deposit, tax }

/// The answers for one receipt photo.
class GoldReceipt {
  GoldReceipt.fromJson(Map<String, dynamic> json)
      : id = json['id'] as int,
        country = json['country'] as String,
        language = json['language'] as String,
        quality = json['quality'] as String,
        split = json['split'] as String,
        complete = json['complete'] as bool,
        store = json['store'] as String?,
        date = json['date'] as String?,
        total = json['total'] as int?,
        lines = [
          for (final line in json['lines'] as List)
            GoldLine.fromJson(line as List),
        ];

  final int id;
  final String country;
  final String language;
  final String quality;
  final String split;

  /// Every charged line is in the photo and the lines add up to the total.
  final bool complete;
  final String? store;
  final String? date;
  final int? total;
  final List<GoldLine> lines;
}

/// Letters and digits only, lower case, accents folded: what has to be right
/// for a person to recognise the item.
String foldName(String text) {
  const from = 'àáâãäåçèéêëìíîïñòóôõöøùúûüýÿ';
  const to = 'aaaaaaceeeeiiiinoooooouuuuyy';
  final out = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    final at = from.indexOf(char);
    if (at >= 0) {
      out.write(to[at]);
    } else if (char == 'ß') {
      out.write('ss');
    } else if (char == 'œ') {
      out.write('oe');
    } else if (RegExp(r'[a-z0-9]').hasMatch(char)) {
      out.write(char);
    }
  }
  return out.toString();
}

/// Without what is no part of a name: a leading count ("2 ", "1x "), an
/// article number before or after it, a leading star.
String bareName(String name) => name
    .replaceFirst(RegExp(r'^[\s*#+/-]+'), '')
    .replaceFirst(RegExp(r'^\d{4,}\s+'), '')
    .replaceFirst(RegExp(r'^\d{1,2}\s*[xX×]?\s+(?=\p{L})', unicode: true), '')
    .replaceFirst(RegExp(r'\s+\d{5,}(\s\S)?$'), '')
    .trim();

/// A handwritten line for comparing: lower case (nobody minds "Milk" for
/// "milk"), one kind of quote and dash, single spaces.
String plainLine(String text) => text
    .toLowerCase()
    .replaceAll(RegExp('[\u{2018}\u{2019}\u{201a}\u{b4}`]'), "'")
    .replaceAll(RegExp('[\u{201c}\u{201d}\u{201e}]'), '"')
    .replaceAll(RegExp('[\u{2010}-\u{2015}]'), '-')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// The words of a line without the punctuation around them.
List<String> plainWords(String text) => [
      for (final word in plainLine(text).split(' '))
        word.replaceAll(
            RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true), ''),
    ].where((word) => word.isNotEmpty).toList();

double nameSimilarity(String a, String b) {
  final left = foldName(bareName(a));
  final right = foldName(bareName(b));
  if (left.isEmpty || right.isEmpty) return left == right ? 1 : 0;
  final longest = math.max(left.length, right.length);
  return 1 - levenshtein(left, right) / longest;
}

int levenshtein(String a, String b) {
  var previous = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final current = List<int>.filled(b.length + 1, 0)..[0] = i;
    for (var j = 1; j <= b.length; j++) {
      current[j] = math.min(
        math.min(current[j - 1] + 1, previous[j] + 1),
        previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1),
      );
    }
    previous = current;
  }
  return previous[b.length];
}

/// How alike two names must be to count as read right.
const double kNameRight = 0.8;

/// Counts over any number of receipts.
class Tally {
  final counts = <String, (int, int)>{};

  void add(String key, bool right, [int weight = 1]) {
    final (hit, all) = counts[key] ?? (0, 0);
    counts[key] = (hit + (right ? weight : 0), all + weight);
  }

  void merge(Tally other) {
    for (final entry in other.counts.entries) {
      final (hit, all) = counts[entry.key] ?? (0, 0);
      counts[entry.key] = (hit + entry.value.$1, all + entry.value.$2);
    }
  }
}

class ReceiptScore {
  ReceiptScore(this.tally, this.problems);
  final Tally tally;

  /// What went wrong, in words, for tuning.
  final List<String> problems;
}

ReceiptScore scoreReceipt(GoldReceipt gold, ReceiptReading reading) {
  final tally = Tally();
  final problems = <String>[];
  final lines = gold.lines;
  final read = reading.items;
  final pairs = _align(lines, read);

  final matched = <int>{};
  var pricesRight = true;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final j = pairs[i];
    if (j != null) matched.add(j);
    final price = j != null && read[j].amountCents == line.cents;
    pricesRight &= price;
    switch (line.kind) {
      case LineKind.item:
        final similarity =
            j == null ? 0.0 : nameSimilarity(line.name, read[j].name);
        final name = similarity >= kNameRight;
        tally
          ..add('price', price)
          ..add('name', name)
          ..add('name exact', similarity == 1)
          ..add('line', price && name);
        if (line.weighed) tally.add('weighed', price);
        if (!price || !name) {
          problems.add('  item "${line.name}" ${line.cents} -> '
              '${j == null ? 'missing' : '"${read[j].name}" ${read[j].amountCents}'}');
        }
      case LineKind.discount:
        tally.add('discount', price);
        if (!price) {
          problems.add('  discount "${line.name}" ${line.cents} missing');
        }
      case LineKind.deposit:
        tally.add('deposit', price);
        if (!price) {
          problems.add('  deposit "${line.name}" ${line.cents} missing');
        }
      case LineKind.tax:
        tally.add('tax', price);
        if (!price) problems.add('  tax "${line.name}" ${line.cents} missing');
    }
  }
  final extra = [
    for (var j = 0; j < read.length; j++)
      if (!matched.contains(j)) read[j],
  ];
  if (gold.complete) {
    tally.add('no extra line', extra.isEmpty);
    for (final item in extra) {
      problems.add('  extra "${item.name}" ${item.amountCents}');
    }
  }
  if (gold.store != null) {
    final right = reading.store != null &&
        (foldName(reading.store!).contains(foldName(gold.store!)) ||
            foldName(gold.store!).contains(foldName(reading.store!)));
    tally.add('store', right);
    if (!right) problems.add('  store "${gold.store}" -> ${reading.store}');
  }
  if (gold.date != null) {
    final date = reading.date?.toIso8601String().substring(0, 10);
    tally.add('date', date == gold.date);
    if (date != gold.date) problems.add('  date ${gold.date} -> $date');
  }
  if (gold.total != null) {
    tally.add('total', reading.totalCents == gold.total);
    if (reading.totalCents != gold.total) {
      problems.add('  total ${gold.total} -> ${reading.totalCents}');
    }
  }
  if (gold.complete) {
    tally.add(
      'whole receipt',
      pricesRight && extra.isEmpty && reading.totalCents == gold.total,
    );
  }
  // The reader's own check must never vouch for a wrong reading.
  if (gold.complete && reading.itemsMatchTotal) {
    tally.add('sum check right', reading.totalCents == gold.total);
  }
  return ReceiptScore(tally, problems);
}

/// Pairs answer lines with read lines, both top to bottom, so that as many
/// prices and names as possible agree.
Map<int, int> _align(List<GoldLine> gold, List<ReceiptItem> read) {
  double worth(int i, int j) {
    final price = gold[i].cents == read[j].amountCents;
    final name = nameSimilarity(gold[i].name, read[j].name);
    if (!price && name < 0.6) return -1;
    return (price ? 1.5 : 0) + name;
  }

  final best = List.generate(
      gold.length + 1, (_) => List<double>.filled(read.length + 1, 0));
  for (var i = gold.length - 1; i >= 0; i--) {
    for (var j = read.length - 1; j >= 0; j--) {
      best[i][j] = math.max(best[i + 1][j], best[i][j + 1]);
      final w = worth(i, j);
      if (w > 0) best[i][j] = math.max(best[i][j], w + best[i + 1][j + 1]);
    }
  }
  final pairs = <int, int>{};
  var i = 0, j = 0;
  while (i < gold.length && j < read.length) {
    final w = worth(i, j);
    if (w > 0 && (best[i][j] - (w + best[i + 1][j + 1])).abs() < 1e-9) {
      pairs[i++] = j++;
    } else if ((best[i][j] - best[i + 1][j]).abs() < 1e-9) {
      i++;
    } else {
      j++;
    }
  }
  return pairs;
}
