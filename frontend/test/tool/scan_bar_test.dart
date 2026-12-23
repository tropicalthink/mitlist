import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/scan/receipt_parser.dart';

import '../../tool/scan_bar/scoring.dart';

void main() {
  final receipts = [
    for (final json in (jsonDecode(
      File('test/fixtures/scan_bar/receipts.json').readAsStringSync(),
    ) as Map<String, dynamic>)['receipts'] as List)
      GoldReceipt.fromJson(json as Map<String, dynamic>),
  ];

  test('every complete receipt adds up to its total', () {
    expect(receipts, hasLength(219));
    for (final receipt in receipts.where((r) => r.complete)) {
      expect(
        receipt.lines.fold<int>(0, (sum, line) => sum + line.cents),
        receipt.total,
        reason: '#${receipt.id}',
      );
    }
  });

  test('tune and holdout hold every language and quality', () {
    for (final split in ['tune', 'holdout']) {
      final half = receipts.where((r) => r.split == split);
      expect(
          half.map((r) => r.language).toSet(), {'en', 'de', 'fr', 'es', 'nl'});
      expect(half.map((r) => r.quality).toSet(), {'A', 'B', 'C'});
    }
  });

  test('a perfect reading scores everything, a poor one says what is wrong',
      () {
    final gold = receipts.firstWhere(
        (r) => r.complete && r.lines.any((l) => l.kind == LineKind.discount));
    ReceiptReading reading(List<ReceiptItem> items) => ReceiptReading(
          store: gold.store,
          date: gold.date == null ? null : DateTime.parse(gold.date!),
          totalCents: gold.total,
          items: items,
        );
    final all = [
      for (final line in gold.lines)
        ReceiptItem(name: line.name, amountCents: line.cents),
    ];
    final perfect = scoreReceipt(gold, reading(all));
    expect(perfect.problems, isEmpty);
    expect(perfect.tally.counts['whole receipt'], (1, 1));

    final missing = scoreReceipt(gold, reading(all.sublist(1)));
    expect(missing.tally.counts['whole receipt'], (0, 1));
    expect(missing.problems, hasLength(1));
  });

  test('names are compared without counts, article numbers and accents', () {
    expect(nameSimilarity('MÜSLI', '2 MUSLI'), 1);
    expect(nameSimilarity('SURFACE WIPES', '563052 SURFACE WIPES'), 1);
    expect(nameSimilarity('Cucumber', 'Cucumber 0082231'), 1);
    expect(nameSimilarity('Milk', 'Bread'), lessThan(0.5));
  });
}
