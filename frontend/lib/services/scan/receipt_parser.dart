import 'dart:math' as math;

import 'ocr_line.dart';
import 'receipt_words.dart';

/// One priced line of a receipt.
class ReceiptItem {
  const ReceiptItem({
    required this.name,
    required this.amountCents,
    this.isAdjustment = false,
  });

  /// The name as printed ("MLD WHT CHDR", "Apfelschorle").
  final String name;

  /// Negative for a discount.
  final int amountCents;

  /// A deposit, discount or coupon: money on the receipt, not a product.
  final bool isAdjustment;

  @override
  String toString() => '$name ${amountCents / 100}';
}

/// What a receipt photo says, as far as it could be read.
class ReceiptReading {
  const ReceiptReading({
    this.store,
    this.date,
    this.totalCents,
    this.items = const [],
  });

  /// A known chain named on the receipt, null when none was recognised.
  final String? store;
  final DateTime? date;

  /// The printed total ("Summe", "TOTAL", "zu zahlen").
  final int? totalCents;
  final List<ReceiptItem> items;

  int get itemsCents => items.fold(0, (sum, item) => sum + item.amountCents);

  /// True when the item lines add up to the printed total: every line was
  /// found and every price read right.
  bool get itemsMatchTotal =>
      totalCents != null && items.isNotEmpty && itemsCents == totalCents;

  /// What the receipt cost: the printed total, else the sum of its lines.
  int? get amountCents => totalCents ?? (items.isEmpty ? null : itemsCents);

  bool get isEmpty => totalCents == null && items.isEmpty && store == null;
}

/// How far apart, in box heights, two boxes' centres may be and still sit on
/// one printed row.
const double kReceiptRowTolerance = 0.5;

/// Turns the lines OCR read from a till receipt into a store, a date, a total
/// and priced items.
///
/// A receipt is a table even when OCR returns it as loose boxes: the name on
/// the left, the price in a right-hand column, sometimes a tax column between.
/// Rows are rebuilt from box positions, and a price only counts when it sits
/// in the price column, so the "1.29" in "4 x 1.29" is never taken for an
/// item. What a row is comes from its words (receipt_words.dart) and then from
/// arithmetic: a receipt adds up, so of the readings a doubtful row allows
/// (an item, a figure that changes nothing, money off) the one that makes the
/// lines come to the printed total is the right one.
class ReceiptParser {
  const ReceiptParser();

  /// How many doubtful figures are tried on a receipt that does not add up.
  static const int _kMaxTries = 24;

  /// Reads a receipt. When its lines do not come to its total, figures the
  /// reader was in doubt about are read the other way, one at a time, and the
  /// one that makes the sum come out is taken.
  ReceiptReading parse(
    List<OcrLine> lines, {
    DateTime? now,
    bool monthFirst = false,
  }) {
    ReceiptReading read(List<OcrLine> lines) =>
        _parse(lines, now: now, monthFirst: monthFirst);
    final first = read(lines);
    if (first.itemsMatchTotal) return first;
    final doubts = [
      for (var i = 0; i < lines.length; i++)
        for (final other in lines[i].alternatives) (i, other),
    ]..sort((a, b) => b.$2.relativeScore.compareTo(a.$2.relativeScore));
    for (final (i, other) in doubts.take(_kMaxTries)) {
      final line = lines[i];
      final tried = read([
        ...lines.take(i),
        OcrLine(text: other.text, bbox: line.bbox, confidence: line.confidence),
        ...lines.skip(i + 1),
      ]);
      // Losing a line is no way to make a sum come out.
      if (tried.itemsMatchTotal && tried.items.length >= first.items.length) {
        return tried;
      }
    }
    return first;
  }

  ReceiptReading _parse(
    List<OcrLine> lines, {
    DateTime? now,
    bool monthFirst = false,
  }) {
    final flat = _rows(lines);
    if (flat.isEmpty) return const ReceiptReading();
    var rows = flat;
    var column = _priceColumn(rows);
    var total = _findTotal(rows, _kinds(rows), column);
    if (!total.addsUp) {
      // Perhaps the paper is curled and prices stand beside the wrong names.
      final levelled = _levelled(lines);
      if (levelled != null) {
        final others = _rows(levelled);
        final otherColumn = _priceColumn(others);
        final other = _findTotal(others, _kinds(others), otherColumn);
        if (other.addsUp ||
            _namelessPrices(others) + 1 < _namelessPrices(flat)) {
          rows = others;
          column = otherColumn;
          total = other;
        }
      }
    }
    final american = _looksAmerican(rows);
    return ReceiptReading(
      store: _store(rows, headerEnd: _firstItemRow(rows, column)),
      date: _date(
        rows,
        now: now ?? DateTime.now(),
        monthFirst: monthFirst || american,
      ),
      totalCents: total.cents,
      items: total.items,
    );
  }

  static List<ReceiptRowKind> _kinds(List<_Row> rows) =>
      [for (final row in rows) receiptRowKind(row.label)];

  static int _namelessPrices(List<_Row> rows) =>
      rows.where((row) => row.amount != null && _letters(row.label) < 2).length;

  // --------------------------------------------------------------- total ---

  /// The total and the lines it is the sum of.
  static _Total _findTotal(
    List<_Row> rows,
    List<ReceiptRowKind> kinds,
    _PriceColumn? column,
  ) {
    // Every row that could say the total, and how often each amount is said
    // again below it (the card slip, the tax table).
    final candidates = <int>[];
    final said = <int, int>{};
    for (var i = 0; i < rows.length; i++) {
      final cents = _anyAmount(rows, i, kinds[i]);
      if (cents == null) continue;
      switch (kinds[i]) {
        case ReceiptRowKind.total || ReceiptRowKind.subtotal:
          if (cents > 0) candidates.add(i);
          said[cents] = (said[cents] ?? 0) + 1;
        case ReceiptRowKind.payment || ReceiptRowKind.tax:
          said[cents] = (said[cents] ?? 0) + 1;
        case ReceiptRowKind.note || ReceiptRowKind.other:
          break;
      }
    }

    // The last line that still equals everything above it is the total: a
    // subtotal does too, but tax or a coupon may follow it.
    ({int cents, List<ReceiptItem> items})? proven;
    // An amount in a row of its own may be the total too, its word unread or
    // never printed; it has to prove itself.
    final bare = [
      for (var i = 0; i < rows.length; i++)
        if ((rows[i].amount?.cents ?? 0) > 0 &&
            _letters(rows[i].text.replaceAll(_currency, '')) == 0)
          i,
    ];
    for (final i in [...candidates, ...bare]..sort()) {
      final cents = _anyAmount(rows, i, kinds[i])!;
      final chosen = _balance(_candidates(rows, kinds, column, end: i), cents);
      if (chosen == null || chosen.isEmpty) continue;
      if (chosen.length < 2 && !candidates.contains(i)) continue;
      if (proven != null && chosen.length < proven.items.length) continue;
      proven = (cents: cents, items: chosen);
    }
    if (proven != null) return proven;
    // Other ways to lay a receipt out: a column after the price (the tax
    // rate), or the total above the items.
    for (final i in candidates) {
      final cents = _anyAmount(rows, i, kinds[i])!;
      final above = _candidates(rows, kinds, column, end: i);
      final below =
          _candidates(rows, kinds, column, start: i + 1, end: rows.length);
      for (final lines in [
        _candidates(rows, kinds, null, end: i, fromRight: 1),
        if (below.where((line) => line.likely).length > above.length) below,
      ]) {
        final chosen = _balance(lines, cents);
        if (chosen != null && chosen.length > 1) {
          return (cents: cents, items: chosen);
        }
      }
    }
    if (candidates.isEmpty) {
      // No row says "total", but the lines come to an amount that is printed.
      for (final fromRight in [0, 1]) {
        final items = [
          for (final line in _candidates(
              rows, kinds, fromRight == 0 ? column : null,
              end: rows.length, fromRight: fromRight))
            if (line.likely) line.item,
        ];
        final sum = items.fold<int>(0, (sum, item) => sum + item.amountCents);
        if (items.length > 1 &&
            rows.any((row) => row.money.any((money) => money.cents == sum))) {
          return (cents: sum, items: items);
        }
      }
    }

    // Nothing adds up: a line was missed or misread.
    int? totalIndex;
    var most = 0;
    for (final i in candidates) {
      final times = said[_anyAmount(rows, i, kinds[i])!]! +
          (kinds[i] == ReceiptRowKind.total ? 1 : 0);
      if (times > most) {
        most = times;
        totalIndex = i;
      }
    }
    var cents = totalIndex == null
        ? null
        : _anyAmount(rows, totalIndex, kinds[totalIndex]);
    if (cents == null) {
      // No readable total: what was paid says it.
      for (var i = 0; i < rows.length; i++) {
        if (kinds[i] != ReceiptRowKind.payment) continue;
        final paid = _anyAmount(rows, i, kinds[i]);
        if (paid == null || paid <= 0) continue;
        final lines = _candidates(rows, kinds, column, end: i);
        final chosen = _balance(lines, paid);
        if (chosen != null && chosen.isNotEmpty) {
          return (cents: paid, items: chosen);
        }
        if (cents == null && (said[paid] ?? 0) >= 2) {
          cents = paid;
          totalIndex = i;
        }
      }
    }
    if (!candidates.any((i) => kinds[i] == ReceiptRowKind.total)) {
      // No row says "total": an amount on its own that is a little more than
      // the subtotal, or about what the lines come to, is it.
      for (final i in bare.reversed) {
        final alone = rows[i].amount!.cents;
        final above = [
          for (final line in _candidates(rows, kinds, column, end: i))
            if (line.likely) line.item.amountCents,
        ];
        final sum = above.fold<int>(0, (sum, cents) => sum + cents);
        final fits = cents == null
            ? above.length > 2 &&
                alone > above.reduce(math.max) &&
                (alone - sum).abs() * 100 <= sum * 15
            : alone > cents && alone * 100 <= cents * 120;
        if (fits) {
          cents = alone;
          totalIndex = i;
          break;
        }
      }
    }
    final end = [
      for (var i = 0; i < rows.length; i++)
        if (i == totalIndex ||
            kinds[i] == ReceiptRowKind.total &&
                candidates.contains(i) &&
                // "Total Alimentaire" is one department's.
                (cents == null || _anyAmount(rows, i, kinds[i])! >= cents))
          i,
      rows.length,
    ].first;
    return (
      cents: cents,
      items: [
        for (final line in _candidates(rows, kinds, column, end: end))
          if (line.likely) line.item,
      ],
    );
  }

  /// The amount on row [i] wherever it stands; a total in large print is
  /// often a row of its own under or over its word.
  static int? _anyAmount(List<_Row> rows, int i, ReceiptRowKind kind) {
    final own = rows[i].amount;
    if (own != null) return own.cents;
    if (kind != ReceiptRowKind.total) return null;
    for (final j in [i + 1, i - 1]) {
      if (j < 0 || j >= rows.length) continue;
      final near = rows[j];
      // "38,91€ 3/": what follows may be a smudge, as long as it is no word.
      if (near.money.length == 1 &&
          _letters(near.text.replaceAll(_currency, '')) == 0) {
        return near.money.single.cents;
      }
    }
    return null;
  }

  // --------------------------------------------------------------- items ---

  /// The priced lines above row [end], each with what else it could be.
  static List<_Candidate> _candidates(
    List<_Row> rows,
    List<ReceiptRowKind> kinds,
    _PriceColumn? column, {
    int start = 0,
    required int end,
    int fromRight = 0,
  }) {
    final out = <_Candidate>[];
    final counted = _printsCounts(rows, kinds);
    String? pending;
    var afterSubtotal = false;
    // A quantity line printed above its item ("2 x 0,99" then "Milk 1,98").
    var countAbove = false;
    for (var i = start; i < end; i++) {
      final row = rows[i];
      final kind = kinds[i];
      final amount = row.amount == null || row.money.length <= fromRight
          ? row.amount
          : row.money[row.money.length - 1 - fromRight];
      final inColumn = amount != null && (column?.holds(amount.right) ?? true);
      final label = _cleanLabel(row.label, counted: counted);

      if (kind == ReceiptRowKind.total || kind == ReceiptRowKind.subtotal) {
        if (amount != null) afterSubtotal = true;
        pending = null;
        continue;
      }
      final quantity = _isQuantity(row.label);
      if (!inColumn) {
        if (quantity || kind != ReceiptRowKind.other) {
          countAbove = quantity;
          continue;
        }
        if (_letters(label) >= 3) pending = label;
        continue;
      }
      if (quantity ||
          label.isEmpty ||
          isPriceModifier(label) ||
          (pending != null && isBetterPrice(label))) {
        // A weight, multi-buy or reduction line prices the name above it.
        if (pending != null) {
          out.add(_Candidate(pending, amount.cents, likely: true));
        } else if (isPriceModifier(label) && out.isNotEmpty) {
          // The old price stays in the sum or not: the total decides.
          out.add(_Candidate(out.last.item.name, amount.cents, likely: false));
        } else if (label.isNotEmpty && i + 1 < end) {
          final next = rows[i + 1];
          final name = _cleanLabel(next.label, counted: counted);
          if (next.amount == null && _letters(name) >= 3) {
            out.add(_Candidate(name, amount.cents, likely: true));
          }
        }
        pending = null;
        continue;
      }
      pending = null;
      if (_letters(label) < 2) continue;
      final deposit = isDepositLabel(label);
      final off = !deposit && isDiscountLabel(label);
      final sure = switch (kind) {
        ReceiptRowKind.tax => afterSubtotal && isAddedTax(row.label),
        ReceiptRowKind.note || ReceiptRowKind.payment => amount.cents < 0,
        // "BONUS BOX 0,00"
        _ => amount.cents != 0,
      };
      out.add(_Candidate(
        label,
        amount.cents,
        likely: sure,
        doubtful: !sure || off || countAbove || kind != ReceiptRowKind.other,
        mayBeOff: off || deposit,
        noted: amount.cents < 0,
      ));
      countAbove = false;
      // "-£0.66" in a savings column beside the full price.
      for (final other in row.money) {
        if (other.cents < 0 && other != amount && amount.cents > 0) {
          out.add(_Candidate(label, other.cents, likely: false));
        }
      }
    }
    return out;
  }

  /// The lines that come to [total], changing as few of the doubtful ones as
  /// possible, or null when none of up to three changes does it.
  static List<ReceiptItem>? _balance(List<_Candidate> lines, int total) {
    var sum = 0;
    final base = <ReceiptItem?>[
      for (final line in lines) line.likely ? line.item : null,
    ];
    for (final item in base) {
      sum += item?.amountCents ?? 0;
    }
    List<ReceiptItem> result(Map<int, ReceiptItem?> changes) => [
          for (var i = 0; i < lines.length; i++)
            if (changes.containsKey(i) ? changes[i] : base[i] case final item?)
              item,
        ];
    if (sum == total) return result(const {});

    // All at once first: every saving in a savings column, every note.
    for (final group in [
      (_Candidate line) => !line.likely && line.item.amountCents < 0,
      (_Candidate line) => line.mayBeOff && line.item.amountCents > 0,
      (_Candidate line) => line.noted && line.likely,
    ]) {
      final changes = <int, ReceiptItem?>{};
      var changed = sum;
      for (var i = 0; i < lines.length; i++) {
        if (!group(lines[i])) continue;
        final before = base[i]?.amountCents ?? 0;
        final ReceiptItem? after;
        if (!lines[i].likely) {
          after = lines[i].item;
        } else if (lines[i].item.amountCents > 0) {
          after = lines[i].flipped;
        } else {
          after = null;
        }
        changes[i] = after;
        changed += (after?.amountCents ?? 0) - before;
      }
      if (changes.isNotEmpty && changed == total) return result(changes);
    }

    final options = <(int, ReceiptItem?, int)>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final now = base[i]?.amountCents ?? 0;
      if (!line.likely) {
        options.add((i, line.item, line.item.amountCents));
        if (line.item.amountCents > 0 && line.mayBeOff) {
          options.add((i, line.flipped, -line.item.amountCents));
        }
        continue;
      }
      if (line.mayBeOff && line.item.amountCents > 0) {
        options.add((i, line.flipped, -2 * now));
      }
      if (line.doubtful || line.noted) options.add((i, null, -now));
    }
    // More changes than this could make almost any sum come out.
    final most = options.length > 24 ? 1 : (options.length > 12 ? 2 : 3);
    Map<int, ReceiptItem?>? search(int from, int left, int missing) {
      if (missing == 0) return {};
      if (left == 0) return null;
      for (var o = from; o < options.length; o++) {
        final (index, item, change) = options[o];
        final rest = search(o + 1, left - 1, missing - change);
        if (rest != null && !rest.containsKey(index)) {
          return {index: item, ...rest};
        }
      }
      return null;
    }

    for (var changes = 1; changes <= most; changes++) {
      final found = search(0, changes, total - sum);
      if (found != null) return result(found);
    }
    return null;
  }

  // ---------------------------------------------------------------- rows ---

  static List<_Row> _rows(List<OcrLine> lines) {
    if (!lines.every((line) => line.bbox != null)) {
      return [
        for (final line in lines)
          if (line.text.trim().isNotEmpty) _Row()..add(line),
      ];
    }
    final sorted = [...lines]
      ..sort((a, b) => _centerY(a.bbox!).compareTo(_centerY(b.bbox!)));
    // Boxes of one printed row share a centre line, though the price box is
    // often a few pixels higher or lower than the name.
    final groups = <List<OcrLine>>[];
    for (final line in sorted) {
      final box = line.bbox!;
      List<OcrLine>? target;
      var best = double.infinity;
      for (final group in groups.reversed.take(3)) {
        final distance = (_centerY(box) - _meanCenter(group)).abs();
        final limit = kReceiptRowTolerance *
            group.map((l) => l.bbox!.height).fold(box.height, math.min);
        if (distance <= limit && distance < best) {
          best = distance;
          target = group;
        }
      }
      (target ?? (groups..add(<OcrLine>[])).last).add(line);
    }
    // A box first grouped with the row above can sit nearer the row below
    // once that row exists ("PRODUCE-GARDEN" / "3.99 F" / "APPLES FUJI"):
    // move it to the row whose other boxes it is closest to.
    for (var i = 0; i < groups.length; i++) {
      for (final line in [...groups[i]]) {
        if (groups[i].length < 2) break;
        final center = _centerY(line.bbox!);
        final rest = [...groups[i]]..remove(line);
        var distance = (center - _meanCenter(rest)).abs();
        List<OcrLine>? better;
        for (final j in [i - 1, i + 1]) {
          if (j < 0 || j >= groups.length || groups[j].isEmpty) continue;
          final other = (center - _meanCenter(groups[j])).abs();
          if (other < distance &&
              other <=
                  kReceiptRowTolerance *
                      math.min(
                          line.bbox!.height,
                          groups[j]
                              .map((l) => l.bbox!.height)
                              .reduce(math.min))) {
            distance = other;
            better = groups[j];
          }
        }
        if (better != null) {
          groups[i].remove(line);
          better.add(line);
        }
      }
    }
    return [
      for (final group in groups)
        if (group.isNotEmpty) _Row()..addAll(group),
    ].where((row) => row.text.isNotEmpty).toList();
  }

  /// [lines] with the price column drawn level with the names. On curled paper
  /// the prices sink or rise against their names little by little down the
  /// receipt, half a row by the end: each price is laid by the drift of those
  /// above it.
  static List<OcrLine>? _levelled(List<OcrLine> lines) {
    if (!lines.every((line) => line.bbox != null)) return null;
    final prices = <OcrLine>[], names = <double>[];
    for (final line in lines) {
      if (_letters(line.text) >= 3) {
        names.add(_centerY(line.bbox!));
      } else if (_money.hasMatch(line.text)) {
        prices.add(line);
      }
    }
    if (prices.length < 6 || names.length < 6) return null;
    prices.sort((a, b) => _centerY(a.bbox!).compareTo(_centerY(b.bbox!)));
    final heights = [for (final price in prices) price.bbox!.height]..sort();
    final height = heights[heights.length ~/ 2];
    var drift = 0.0;
    final moved = Map<OcrLine, OcrLine>.identity();
    for (final price in prices) {
      final box = price.bbox!;
      final at = _centerY(box) - drift;
      final off = names
          .map((name) => at - name)
          .reduce((a, b) => a.abs() <= b.abs() ? a : b);
      if (off.abs() <= 0.6 * height) drift += 0.3 * off;
      moved[price] = OcrLine(
        text: price.text,
        confidence: price.confidence,
        bbox: OcrBBox(box.left, box.top - drift, box.width, box.height),
        markStatus: price.markStatus,
        alternatives: price.alternatives,
      );
    }
    return [for (final line in lines) moved[line] ?? line];
  }

  static double _meanCenter(List<OcrLine> group) =>
      group.map((l) => _centerY(l.bbox!)).reduce((a, b) => a + b) /
      group.length;

  static double _centerY(OcrBBox box) => box.top + box.height / 2;

  /// The right edge prices line up on, from the rows that end in one.
  static _PriceColumn? _priceColumn(List<_Row> rows) {
    final rights = <double>[
      for (final row in rows)
        if (row.amount?.right case final right?) right,
    ]..sort();
    final heights = <double>[
      for (final row in rows)
        if (row.minHeight.isFinite) row.minHeight,
    ]..sort();
    if (rights.length < 2 || heights.isEmpty) return null;
    return _PriceColumn(
      rights[rights.length ~/ 2],
      2.5 * heights[heights.length ~/ 2],
    );
  }

  static int _firstItemRow(List<_Row> rows, _PriceColumn? column) {
    for (var i = 0; i < rows.length; i++) {
      final amount = rows[i].amount;
      if (amount != null &&
          (column?.holds(amount.right) ?? true) &&
          _letters(_cleanLabel(rows[i].label)) >= 2) {
        return i;
      }
    }
    return rows.length;
  }

  // --------------------------------------------------------------- money ---

  static final RegExp _currency =
      RegExp(r'[€$£]|\b(?:eur|euros?|gbp|usd|chf)\b', caseSensitive: false);

  /// Money anywhere in a row: "1.39", "\$16.48", "-1.98", "2,85-", "1.234,56".
  /// Not a rate ("22,00%"), a weight ("0,480 kg") or a size ("0,75L").
  static final RegExp _money = RegExp(
    r'(?<![\d.,/])([-–—]\s?)?(?:[€$£]\s?)?([-–—]\s?)?'
    r'(\d{1,3}(?:[.,]\d{3})+|\d{1,6})\s?[.,]\s?(\d{2})(\d(?=[\sA-Z)]*$))?'
    r'(?![\d%]|[.,]\d|\s?(?:%|kg|g|l|cl|ml|lb|oz|cm|m)\b)',
    caseSensitive: false,
  );

  /// What may follow the price in its row: a currency, a minus, tax codes.
  static final RegExp _afterPrice = RegExp(
    r'^\s?(?:€|eur|euro|e|£|\$)?\s?(-(?!\w{2}))?(?:\s?\(?[a-z0-9]{1,2}\)?|\s?[*#)|.,:;])*\s?(-)?$',
    caseSensitive: false,
  );

  // -------------------------------------------------------------- labels ---

  static final RegExp _leadingCount =
      RegExp(r'^\d{1,3}\s(?=[*#]?\s?\p{L}{2})', unicode: true);

  static bool _printsCounts(List<_Row> rows, List<ReceiptRowKind> kinds) {
    var counted = 0, priced = 0;
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].amount == null || kinds[i] != ReceiptRowKind.other) continue;
      if (_letters(rows[i].label) < 3 || isDiscountLabel(rows[i].label)) {
        continue;
      }
      priced++;
      if (_leadingCount.hasMatch(rows[i].label)) counted++;
    }
    return counted > 0 && counted >= priced * 0.6;
  }

  static final RegExp _percent = RegExp(r'\d{1,2}(?:[.,]\d{1,2})?\s?%');

  /// The name without what is printed around it: a count, an article number,
  /// a tax rate, a star.
  ///
  /// [counted]: this till prints how many before every name, so a leading
  /// number is a count; elsewhere it is part of the name ("6 DOUGHNUTS").
  static String _cleanLabel(String label, {bool counted = false}) {
    var name = label.trim();
    if (!name.startsWith(RegExp(r'-?\s?\d+\s?%'))) {
      name = name.replaceAll(RegExp(_percent.pattern + r'\s*$'), ' ');
    }
    name = name
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[\s*#|_.,:;]+|[\s*#|_:;=€$£]+$'), '')
        // An article number, and the tax letter or count before it.
        .replaceFirst(
            RegExp(
                r'^(?:\d{1,2}\s?[xX]\s)?(?:[A-Z\d]{1,2}\s)?\d{5,}\s+(?=.*\p{L}{2})',
                unicode: true),
            '')
        .replaceFirst(RegExp(r'^\d\s?\*(?=\w)'), '')
        .replaceFirst(
            RegExp(r'^\d+[.,]\d{3}\s?kg\s+', caseSensitive: false), '')
        .replaceFirst(
            RegExp(
                r'^\d{1,3}\s?(?:[xX×*]\s?|st(?:k|ck)?\.?\s)(?=[*#]?\s?\p{L}{2})',
                unicode: true),
            '')
        .replaceFirst(counted ? _leadingCount : RegExp(r'^$'), '')
        .replaceFirst(RegExp(r'\s+\d{6,}(\s?\S{1,2})?$'), '')
        .replaceFirst(
            RegExp(r'\s+\d{1,3}\s?(?:st(?:k|ck)?\.?|x)?\s?[xX×*@]$'), '')
        .replaceFirst(RegExp(r'\s*\.{2,}$'), '');
    return name.trim();
  }

  /// "4 x 1.29", "2 unitats x", "0.217 kg NET @ \$3.90/kg", "3 stuks", "Qty 2":
  /// how a line was priced, not a line of its own.
  static bool _isQuantity(String label) {
    final text = foldReceiptText(label).trim();
    // "2X 4007965015007 ELMEX": a count, an article number and a name.
    if (RegExp(r'\d{6,}\s+\S*[a-z]{3}').hasMatch(text)) return false;
    // "2x1 GRAN BUSCA": an offer, not a count.
    if (RegExp(r'^\d ?x ?\d\s+(?!stu?e?ck|stk)[a-z]{2}').hasMatch(text)) {
      return false;
    }
    if (text.contains('@') && _letters(text) <= 12) return true;
    if (RegExp(r'^\d{1,4}(?:[.,]\d+)?\s*(?:(?:kg|g|l|lb|stk?|stuks?|stuck|pcs?|'
            r'u[mn][i1l]?|uds?|unitats|unidades|ea|each|x)\.?\s*)?[x×*]\s*'
            r'(?:[\d€$£(]|e\s?\d|eur|$)')
        .hasMatch(text)) {
      return true;
    }
    // "0,515 kg", never "430G PROVITAL".
    final weight =
        RegExp(r'^[\d.,\s]+(?:kg|g|lbs?|[1i]b|oz|l)\b').matchAsPrefix(text);
    if (weight != null &&
        !RegExp(r'[a-z]{3}').hasMatch(text
            .substring(weight.end)
            .replaceAll(RegExp(r'\b(?:net|netto|eur|euro|tare|brut)\b'), ''))) {
      return true;
    }
    if (RegExp(r'/\s?(?:kg|lb|100\s?g|l|st|stk|ea|each|un)\b').hasMatch(text) &&
        RegExp(r'\d').hasMatch(text) &&
        _letters(text) <= 14) {
      return true;
    }
    return RegExp(r'^(?:qty|quantity|menge|anzahl|quantite|qte|aantal|cantidad)'
            r'\W*\d')
        .hasMatch(text);
  }

  static int _letters(String text) =>
      RegExp(r'\p{L}', unicode: true).allMatches(text).length;

  // --------------------------------------------------------------- store ---

  /// A known chain named on the receipt. Logos come out of OCR mangled
  /// ("L+DL"), so the header, above the first item, also accepts a name one
  /// letter off; below it only an exact name counts ("FOR SHOPPING AT
  /// TESCO").
  static String? _store(List<_Row> rows, {required int headerEnd}) {
    String? best;
    var bestScore = 0;
    void vote(String chain, int score) {
      if (score > bestScore) {
        best = chain;
        bestScore = score;
      }
    }

    for (var i = 0; i < rows.length; i++) {
      final header = i < headerEnd;
      final text = rows[i].text;
      final whole = receiptLetters(text);
      if (whole.isEmpty) continue;
      if (header && RegExp(r'M\s?&\s?S\b').hasMatch(text)) vote('M&S', 90);
      final words = [
        for (final word in text.split(RegExp(r'[\s/]+'))) receiptLetters(word),
      ];
      if (i + 1 < headerEnd) {
        // A name set in two rows: "Getränke" over "HOFFMANN".
        final both = whole + receiptLetters(rows[i + 1].text);
        final chain = both.length < 8 ? null : receiptChains[both];
        if (chain != null) vote(chain, 95);
      }
      // "Netto" and "Brutto" also head the tax table.
      final taxTable = whole.contains('brutto') || whole.contains('mwst');
      for (final MapEntry(:key, value: chain) in receiptChains.entries) {
        if (key == 'netto' && (taxTable || !header)) continue;
        final size = key.length;
        if (whole == key) {
          vote(chain, (header ? 100 : 60) + size);
        } else if (words.contains(key) &&
            !const {'target', 'combi', 'consum', 'fresh'}.contains(key)) {
          vote(chain, (header ? 80 : 40) + size);
        } else if (size >= 7 && _names(words, key)) {
          vote(chain, (header ? 80 : 40) + size);
        } else if (size >= 4 &&
            RegExp('(?:www|@|\\.)$key|$key(?:de|fr|es|nl|com|couk|be|at)\\b')
                .hasMatch(whole)) {
          vote(chain, 30 + size);
        } else if (header && size >= 4) {
          for (final word in words) {
            // A short name is easily one letter off a word of the address.
            if (word.length >= 3 &&
                (size > 6 || word == whole) &&
                (word.length - size).abs() <= 1 &&
                _editDistance(word, key) <= 1) {
              vote(chain, 10 + size);
            }
          }
        }
      }
    }
    return best ?? _ownName(rows, headerEnd: headerEnd);
  }

  /// Whether [words] say [key] as words of their own ("Holland & Barrett",
  /// "KAUFLANDSTIFTUNG"): "ATÚN AL NATURAL" is not Alnatura.
  static bool _names(List<String> words, String key) {
    for (var i = 0; i < words.length; i++) {
      if (words[i].startsWith(key)) return true;
      var said = '';
      for (var j = i; j < words.length && said.length < key.length; j++) {
        said += words[j];
      }
      if (said == key) return true;
    }
    return false;
  }

  /// A shop that is no chain, by the name it prints at the top. Only a line
  /// that says it is a shop counts: a wrong name is worse than none, and the
  /// first line is as often a street, an owner or a greeting.
  static String? _ownName(List<_Row> rows, {required int headerEnd}) {
    // "Marienthaler Früchtchen" over "Inhaberin Karen Menges".
    if (rows.length > 1 &&
        RegExp(r'^(?:inhaber|inh\b|proprietaire|propietari|eigenaar)')
            .hasMatch(foldReceiptText(rows[1].text)) &&
        _letters(rows[0].text) > 3 &&
        !RegExp(r'[\d:@]').hasMatch(rows[0].text)) {
      return rows[0].text.trim();
    }
    for (final row in rows.take(math.min(headerEnd, 5))) {
      final text = row.text.trim();
      final words = text.split(RegExp(r'\s+'));
      if (words.length < 2 ||
          words.length > 4 ||
          RegExp(r'[\d:@]').hasMatch(text) ||
          !words.any((w) => receiptShopWords.contains(receiptLetters(w)))) {
        continue;
      }
      if (text != text.toUpperCase()) return text;
      return [
        for (final word in words) word[0] + word.substring(1).toLowerCase(),
      ].join(' ');
    }
    return null;
  }

  static int _editDistance(String a, String b) {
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

  // ---------------------------------------------------------------- date ---

  static final RegExp _isoDate =
      RegExp(r'(?<!\d)((?:19|20)\d{2})([-/.])(\d{1,2})\2(\d{1,2})(?!\d)');
  static final RegExp _shortDate = RegExp(
      r'(?<![\d/.-])(\d{1,2})\s?([./-])\s?(\d{1,2})\s?\2\s?((?:19|20)\d{2}|\d{2})(?![/-]?\d{0,1}[/-])');
  static final RegExp _wordDate = RegExp(
      r"(?<!\d)(\d{1,2})(?:st|nd|rd|th|er|\.)?[\s./-]?(?:de |d')?"
      r"(\p{L}{3,10})\.?[\s./'-]{0,2}(?:de )?((?:19|20)\d{2}|\d{2})(?!\d)",
      unicode: true);
  static final RegExp _wordDateUs = RegExp(
      r'(\p{L}{3,9})\.?\s?(\d{1,2})(?:st|nd|rd|th)?,?\s((?:19|20)\d{2})(?!\d)',
      unicode: true);

  /// Dates that are not the day of the shopping.
  static final RegExp _otherDay = RegExp(
      r'valid|gultig|jusqu|hasta|fins al|t/m|tot en met|\bbis\b|until|expir|'
      r'before|caduc|due|ruckgabe|umtausch|return|exp\b');

  static final RegExp _clock = RegExp(r'\d{1,2}\s?[:h]\s?\d{2}');

  /// The day of the shopping: of the plausible dates the one said most often,
  /// or beside a time. A slashed one is month first when its second part
  /// cannot be a month, or when [monthFirst] says dates are written that way.
  static DateTime? _date(
    List<_Row> rows, {
    required DateTime now,
    required bool monthFirst,
  }) {
    final latest = now.add(const Duration(days: 1));
    final votes = <DateTime, double>{};
    void vote(DateTime? date, String row) {
      if (date == null || date.isAfter(latest)) return;
      final other = _otherDay.hasMatch(foldReceiptText(row));
      votes[date] = (votes[date] ?? 0) +
          (other ? 0.1 : 1) +
          (_clock.hasMatch(row) ? 0.5 : 0);
    }

    int fullYear(String text) {
      final year = int.parse(text);
      if (text.length > 2) return year;
      return 2000 + year > latest.year ? 1900 + year : 2000 + year;
    }

    for (final row in rows) {
      final text = row.text;
      for (final match in _isoDate.allMatches(text)) {
        vote(
          _validDate(int.parse(match.group(1)!), int.parse(match.group(3)!),
              int.parse(match.group(4)!)),
          text,
        );
      }
      for (final match in _shortDate.allMatches(text)) {
        final first = int.parse(match.group(1)!);
        final second = int.parse(match.group(3)!);
        final year = fullYear(match.group(4)!);
        final bool isMonthFirst;
        if (match.group(2) == '.') {
          isMonthFirst = false;
        } else if (second > 12) {
          isMonthFirst = true;
        } else if (first > 12) {
          isMonthFirst = false;
        } else {
          isMonthFirst = monthFirst;
        }
        vote(
          isMonthFirst
              ? _validDate(year, first, second)
              : _validDate(year, second, first),
          text,
        );
      }
      for (final match in _wordDate.allMatches(text)) {
        final month = receiptMonth(match.group(2)!);
        if (month == null) continue;
        vote(
          _validDate(
              fullYear(match.group(3)!), month, int.parse(match.group(1)!)),
          text,
        );
      }
      for (final match in _wordDateUs.allMatches(text)) {
        final month = receiptMonth(match.group(1)!);
        if (month == null) continue;
        vote(
          _validDate(
              int.parse(match.group(3)!), month, int.parse(match.group(2)!)),
          text,
        );
      }
    }
    DateTime? best;
    for (final MapEntry(key: date, value: count) in votes.entries) {
      if (best == null || count > votes[best]!) best = date;
    }
    return best;
  }

  static DateTime? _validDate(int year, int month, int day) {
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final date = DateTime(year, month, day);
    return date.month == month ? date : null;
  }

  static bool _looksAmerican(List<_Row> rows) {
    var tax = false, dollars = false;
    for (final row in rows) {
      final text = row.text;
      if (RegExp(r'[€£]|\bGST\b|\bABN\b').hasMatch(text)) return false;
      if (RegExp(r'\b[A-Z]{2},? \d{5}(?:-\d{4})?\b').hasMatch(text)) {
        return true;
      }
      if (RegExp(r'\bTAX\b', caseSensitive: false).hasMatch(text)) tax = true;
      if (text.contains(r'$')) dollars = true;
    }
    return tax && dollars;
  }
}

/// A priced line and what else it could be.
class _Candidate {
  _Candidate(
    String name,
    int cents, {
    required this.likely,
    this.doubtful = false,
    this.mayBeOff = false,
    this.noted = false,
  }) : item = _item(name, cents);

  final ReceiptItem item;

  /// Counted unless the total says otherwise.
  final bool likely;

  /// May be left out to reach the total.
  final bool doubtful;

  /// Printed without a minus, but its words say money off (or a deposit that
  /// may have been handed back).
  final bool mayBeOff;

  /// Money off that some tills only mention and never take off.
  final bool noted;

  ReceiptItem get flipped => _item(item.name, -item.amountCents);

  static ReceiptItem _item(String name, int cents) => ReceiptItem(
        name: name,
        amountCents: cents,
        isAdjustment: cents < 0 ||
            isDepositLabel(name) ||
            isDiscountLabel(name) ||
            isAddedTax(name),
      );
}

class _Money {
  const _Money(this.cents, this.start, this.end, this.right);
  final int cents;

  /// Where it stands in the row's text.
  final int start;
  final int end;

  /// Its right edge on the page, when the row has boxes.
  final double? right;
}

class _PriceColumn {
  const _PriceColumn(this.right, this.tolerance);
  final double right;
  final double tolerance;

  bool holds(double? edge) => edge == null || (edge - right).abs() <= tolerance;
}

/// One printed row: the boxes OCR returned for it, left to right.
typedef _Total = ({int? cents, List<ReceiptItem> items});

extension on _Total {
  bool get addsUp =>
      items.isNotEmpty &&
      items.fold<int>(0, (sum, item) => sum + item.amountCents) == cents;
}

class _Row {
  final List<OcrLine> _lines = [];

  double minHeight = double.infinity;

  void add(OcrLine line) {
    _lines.add(line);
    final box = line.bbox;
    if (box != null) {
      minHeight = math.min(minHeight, box.height);
      _lines.sort((a, b) => (a.bbox?.left ?? 0).compareTo(b.bbox?.left ?? 0));
    }
    _parsed = false;
  }

  void addAll(Iterable<OcrLine> lines) => lines.forEach(add);

  String get text => _lines.map((line) => line.text.trim()).join(' ').trim();

  bool _parsed = false;
  List<_Money> _found = const [];
  _Money? _amount;
  String _label = '';

  /// Every amount in the row, left to right.
  List<_Money> get money {
    _parse();
    return _found;
  }

  /// The amount the row ends in, if any.
  _Money? get amount {
    _parse();
    return _amount;
  }

  /// The row without its figures: the words before the first amount.
  String get label {
    _parse();
    return _label;
  }

  void _parse() {
    if (_parsed) return;
    _parsed = true;
    final text = _readable(
      [for (final line in _lines) _spacedPrice(line.text.trim())].join(' '),
    );
    _found = [
      for (final match in ReceiptParser._money.allMatches(text))
        if (match.group(3)!.replaceAll(RegExp(r'[.,]'), '').length <= 7)
          _Money(
            _cents(match),
            match.start,
            match.end,
            _rightOf(match.end - (match.group(5) == null ? 0 : 1)),
          ),
    ];
    _amount = null;
    if (_found.isNotEmpty) {
      final last = _found.last;
      final after =
          ReceiptParser._afterPrice.firstMatch(text.substring(last.end));
      if (after != null) {
        final minus = after.group(1) != null || after.group(2) != null;
        _amount = minus && last.cents > 0
            ? _Money(-last.cents, last.start, last.end, last.right)
            : last;
        if (minus) _found = [..._found.take(_found.length - 1), _amount!];
      }
    }
    if (_amount == null) {
      _label = text;
      return;
    }
    // "Milk 1,29 x 2 2,58": the unit price and count are no part of the name.
    _label = text.substring(0, _found.first.start).trim();
    if (ReceiptParser._letters(_label) == 0 && _found.length > 1) {
      _label = text.substring(0, _amount!.start).trim();
    }
    _label = _withoutCount(_label);
    _label = _label.replaceAll(RegExp(r'\s[-–—]?[€$£]?$'), '').trim();
  }

  /// Without a count standing in a column of its own after the name.
  String _withoutCount(String label) {
    var start = 0;
    OcrLine? before;
    for (final line in _lines) {
      final words = line.text.trim();
      final end = start + words.length;
      final box = line.bbox, last = before?.bbox;
      if (end == label.length &&
          box != null &&
          last != null &&
          RegExp(r'^\d{1,2}$').hasMatch(words) &&
          box.left - (last.left + last.width) > 2 * box.height) {
        return label.substring(0, start).trim();
      }
      before = line;
      start = end + 1;
    }
    return label;
  }

  static int _cents(RegExpMatch match) {
    final whole = int.parse(match.group(3)!.replaceAll(RegExp(r'[.,]'), ''));
    final cents = whole * 100 + int.parse(match.group(4)!);
    return match.group(1) != null || match.group(2) != null ? -cents : cents;
  }

  /// A price alone in its box whose point was not read ("30 14"), and a tax
  /// letter that would read as a unit ("1,58 G" is not grams).
  static String _spacedPrice(String text) => text
      .replaceFirstMapped(
        RegExp(r'^([€$£]?\d{1,3}) (\d{2}(?: [A-Z]{1,2})?)$'),
        (match) => '${match[1]}.${match[2]}',
      )
      .replaceFirst(RegExp(r'(?<=^[€$£]?\d{1,3}[.,]\d{2}) [GL]$'), ' A');

  /// Letters read for digits inside a price: "1.O9", "l2,50".
  static String _readable(String text) => text.replaceAllMapped(
        RegExp(r'(?<![\p{L}\d])[\dOolI]*[.,][\dOolI]{2}(?![\p{L}\d])',
            unicode: true),
        (match) => RegExp(r'\d').hasMatch(match[0]!) &&
                RegExp(r'^[\dOolI]').hasMatch(match[0]!)
            ? match[0]!
                .replaceAll(RegExp('[Oo]'), '0')
                .replaceAll(RegExp('[lI]'), '1')
            : match[0]!,
      );

  /// The page position after the [end]th character of the row's text.
  double? _rightOf(int end) {
    var start = 0;
    for (final line in _lines) {
      final length = line.text.trim().length;
      if (end <= start + length) {
        final box = line.bbox;
        if (box == null || length == 0) return null;
        return box.left + box.width * (end - start) / length;
      }
      start += length + 1;
    }
    return null;
  }
}
