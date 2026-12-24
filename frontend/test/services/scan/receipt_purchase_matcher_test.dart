// Which receipt lines become purchases, on the shipped words.
//
// Receipt text is shorthand ("ORANGE NET", "TUNA STEAKS"). The matcher only accepts items the household already
// keeps track of. This runs the six Commons receipts against a simulated
// household that has bought everyday versions of what is on them.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/scan/canonical_link_service.dart';
import 'package:mitlist/services/scan/canonical_resolver_service.dart';
import 'package:mitlist/services/scan/receipt_parser.dart';
import 'package:mitlist/services/scan/receipt_purchase_matcher.dart';
import 'package:mitlist/services/scan/scan_models.dart';
import 'package:mitlist/storage/app_database.dart';

import '../../support/memory_db.dart';
import '../../support/words.dart';

ReceiptReading _receipt(String id) {
  final json = jsonDecode(
    File('test/fixtures/receipts/$id.ocr.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  return const ReceiptParser().parse([
    for (final line in (json['lines'] as List).cast<Map<String, dynamic>>())
      OcrLine(
        text: line['text'] as String,
        bbox: () {
          final b = (line['bbox'] as List).cast<num>();
          return OcrBBox(b[0].toDouble(), b[1].toDouble(), b[2].toDouble(),
              b[3].toDouble());
        }(),
      ),
  ], now: DateTime(2026, 10, 31));
}

/// Everyday items the simulated household has bought before.
const _household = [
  'orange',
  'tuna',
  'banana',
  'apple',
  'grape_juice',
  'apple_juice',
  'cheddar',
  'peas',
  'corn',
  'rice',
  'mineral_water',
  'cookies',
  'doughnut',
  'bread_roll',
  'milk',
  'pancake',
  'porridge',
  'quark',
  'apple_spritzer',
  'granola_bar',
  'milk_roll',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late ReceiptPurchaseMatcher matcher;

  setUpAll(() async {
    db = memoryDb();
    attachWords(db);
    matcher = ReceiptPurchaseMatcher(
      db,
      CanonicalLinkService(CanonicalResolverService(db)),
    );
    var n = 0;
    for (final id in _household) {
      for (var week = 0; week < 3; week++) {
        await db.insertPurchaseHistory(PurchaseHistoryTableCompanion.insert(
          id: 'p${n++}',
          groupId: 'home',
          canonicalItemId: Value(id),
          purchasedAt: DateTime(2026, 9, 1 + 7 * week),
        ));
      }
    }
  });

  tearDownAll(() => db.close());

  Future<Map<String, double>> bought(String receipt) async => {
        for (final p in await matcher.match(_receipt(receipt), 'home'))
          p.canonicalItemId: p.quantity,
      };

  test('receipt lines become the household\'s own items', () async {
    // Three bottles of "Apfeldirektsaft" are the household's apple juice.
    expect(await bought('aldi_2006'), {
      'apple_spritzer': 2,
      'grape_juice': 3,
      'apple_juice': 3,
      'granola_bar': 1
    });
    expect(await bought('lidl_aurich_2019'), {'milk_roll': 1});
    // "ORANGE NET" is the household's oranges, not orange zest; "TUNA
    // STEAKS" links to tuna salad, which this household never buys.
    expect(await bought('tesco_1994'),
        {'cookies': 1, 'bread_roll': 1, 'rice': 1, 'orange': 1});
    expect(await bought('woolworths'), {'apple': 1, 'banana': 1});
    expect(await bought('savemart_2010'), isEmpty);
    expect(await bought('italian_iva'), isEmpty);
  });

  test('a household with no history learns nothing from a receipt', () async {
    expect(await matcher.match(_receipt('aldi_2006'), 'new-home'), isEmpty);
  });

  test('a receipt ticks the open list items it covers', () async {
    final listed = DateTime(2026, 10, 30);
    ListsTableCompanion list(String id, String type, DateTime updated) =>
        ListsTableCompanion.insert(
          id: id,
          groupId: 'home',
          name: id,
          type: type,
          createdAt: listed,
          updatedAt: updated,
        );
    var position = 0;
    ListItemsTableCompanion item(
      String id,
      String listId,
      String name,
      String? canonical, {
      bool checked = false,
      DateTime? added,
    }) =>
        ListItemsTableCompanion.insert(
          id: id,
          listId: listId,
          name: name,
          quantity: 1,
          unit: '',
          checked: checked,
          position: position++,
          canonicalItemId: Value(canonical),
          createdAt: added ?? listed,
          updatedAt: added ?? listed,
        );
    await db.upsertListsRows([
      list('weekly', 'shopping', listed),
      // More recent, but the receipt covers less of it.
      list('party', 'shopping', listed.add(const Duration(hours: 5))),
      list('errands', 'todo', listed),
    ]);
    await db.upsertListItemsRows([
      item('w-apples', 'weekly', 'Apples', 'apple'),
      item('w-bananas', 'weekly', 'Bananas', 'banana'),
      item('w-milk', 'weekly', 'Milk', 'milk'),
      item('w-done', 'weekly', 'Bananas', 'banana', checked: true),
      item('w-unlinked', 'weekly', 'apples', null),
      item('p-bananas', 'party', 'Bananas', 'banana'),
      item('e-bananas', 'errands', 'Bananas for Mum', 'banana'),
    ]);

    final purchases = await matcher.match(_receipt('woolworths'), 'home');
    Future<List<String>> ticked(DateTime boughtBy) async => [
          for (final item in await matcher.openListItems(purchases, 'home',
              boughtBy: boughtBy))
            item.itemId,
        ];

    // One line ticks one item, on the list being shopped; the milk was not
    // bought, the checked row is done, the to-do list is not shopping.
    expect(await ticked(DateTime(2026, 10, 31)),
        unorderedEquals(['w-apples', 'w-bananas']));
    // Things listed after the receipt was printed were not on it.
    expect(await ticked(DateTime(2026, 10, 29)), isEmpty);
    expect(await matcher.openListItems(const [], 'home', boughtBy: listed),
        isEmpty);

    // A line this device had not read yet: its list is read first.
    final asked = <String>[];
    final found = await matcher.openListItems(
      purchases,
      'home',
      boughtBy: DateTime(2026, 10, 31),
      complete: (listId) async {
        asked.add(listId);
        if (listId == 'party') {
          await db.upsertListItemsRows([
            item('p-apples', 'party', 'Apples', 'apple'),
            item('p-more', 'party', 'Bananas', 'banana'),
            item('p-most', 'party', 'Apples', 'apple'),
          ]);
        }
      },
    );
    expect(asked, unorderedEquals(['weekly', 'party']));
    expect(found.map((item) => item.itemId),
        unorderedEquals(['p-apples', 'p-bananas']));
  });
}
