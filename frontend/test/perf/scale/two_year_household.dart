// A household two years into mitlist, for the scale harness (plans/064):
// thousands of list items and purchases, hundreds of expenses, a long
// pinwall, and two more households the same person belongs to. The rows are
// deterministic (one seeded Random) and exist twice from one description:
// as this phone's database after two years ([seed]) and as the server's
// answers ([ScaleServer]), so a test can open the app on either.

import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart' show RequestOptions;
import 'package:drift/drift.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/storage/app_database.dart';

import '../../support/fake_network.dart';
import '../../support/offline_app.dart';

String _iso(DateTime t) => t.toUtc().toIso8601String();

class TwoYearHousehold {
  TwoYearHousehold._();

  /// The same ids as the offline harness's household, so [OfflineApp]
  /// opens on it.
  static const groupId = Household.groupId;
  static const bigListId = Household.listId;
  static const otherGroups = [
    'aaaaaaaa-0000-4000-8000-000000000002',
    'aaaaaaaa-0000-4000-8000-000000000003',
  ];
  static const members = [
    Household.me,
    Household.sam,
    'bbbbbbbb-0000-4000-8000-000000000003',
    'bbbbbbbb-0000-4000-8000-000000000004',
  ];

  /// The weekly shop: 300 lines, 200 still open.
  static const bigListItems = 300;
  static const bigListOpen = 200;
  static const lists = 15;
  static const canonicals = 260;
  static const purchases = 8000;
  static const expenses = 800;
  static const notes = 400;

  /// "Now" for the fixture: two years after the household started.
  static final now = DateTime.utc(2026, 12, 1, 18);
  static final start = now.subtract(const Duration(days: 730));

  static String listId(int i) => i == 0
      ? bigListId
      : 'cccccccc-0000-4000-8000-${i.toString().padLeft(12, '0')}';
  static String canonicalId(int i) =>
      'dddddddd-0000-4000-8000-${i.toString().padLeft(12, '0')}';
  static String itemId(int list, int i) =>
      'eeeeeeee-${list.toString().padLeft(4, '0')}-4000-8000-${i.toString().padLeft(12, '0')}';
  static String expenseId(int e) =>
      'ffffffff-0000-4000-8000-${e.toString().padLeft(12, '0')}';

  static const _words = [
    'Milk',
    'Bread',
    'Eggs',
    'Butter',
    'Cheese',
    'Apples',
    'Bananas',
    'Tomatoes',
    'Onions',
    'Garlic',
    'Rice',
    'Pasta',
    'Coffee',
    'Tea',
    'Yogurt',
    'Chicken',
    'Carrots',
    'Potatoes',
    'Lemons',
    'Spinach',
  ];
  static String canonicalName(int i) =>
      '${_words[i % _words.length]} ${i ~/ _words.length}';

  /// Every list as the server sends it, items included, households in order.
  static final List<Map<String, dynamic>> listsJson = _lists();

  /// Every expense of the household as the server sends it, newest first.
  static final List<Map<String, dynamic>> expensesJson = _expenses();

  /// The pinwall, newest first.
  static final List<Map<String, dynamic>> postsJson = [
    for (var n = 0; n < notes; n++)
      PinwallPost(
        id: '99999999-0000-4000-8000-${n.toString().padLeft(12, '0')}',
        groupId: groupId,
        userId: members[n % members.length],
        content: 'Note $n: the bins go out on Thursday, '
            'and the plumber comes at nine.',
        createdAt: now.subtract(Duration(hours: n * 40)),
        posX: (n % 20) * 180.0,
        posY: (n ~/ 20) * 220.0,
      ).toJson(),
  ];

  static List<Map<String, dynamic>> _lists() {
    final random = Random(64);
    final out = <Map<String, dynamic>>[];
    var index = 0;
    for (final group in [groupId, ...otherGroups]) {
      final count = group == groupId ? lists : 5;
      for (var l = 0; l < count; l++, index++) {
        final size = index == 0 ? bigListItems : 30 + random.nextInt(51);
        final open = index == 0 ? bigListOpen : size * 2 ~/ 3;
        final items = [
          for (var i = 0; i < size; i++)
            () {
              final c = random.nextInt(canonicals);
              final created = start.add(Duration(days: random.nextInt(730)));
              return <String, dynamic>{
                'id': itemId(index, i),
                'list_id': listId(index),
                'name': canonicalName(c),
                'quantity': 1 + random.nextInt(3),
                'unit': '',
                'checked': i >= open,
                'position': i,
                'canonical_item_id': canonicalId(c),
                'added_by': members[i % members.length],
                'created_at': _iso(created),
                'updated_at': _iso(now),
              };
            }(),
        ];
        out.add({
          'id': listId(index),
          'group_id': group,
          'name': index == 0 ? Household.listName : 'List $index',
          'type': l == count - 1 ? 'todo' : 'shopping',
          'item_count': open,
          'item_preview': [for (final i in items.take(5)) i['name']],
          'created_at': _iso(start),
          'updated_at': _iso(now),
          'items': items,
        });
      }
    }
    return out;
  }

  static List<Map<String, dynamic>> _expenses() {
    final random = Random(65);
    return [
      for (var e = 0; e < expenses; e++)
        () {
          final amount = 500 + random.nextInt(15000);
          final date = now.subtract(
            Duration(hours: e * 21 + random.nextInt(8)),
          );
          return <String, dynamic>{
            'id': expenseId(e),
            'group_id': groupId,
            'payer_id': members[random.nextInt(members.length)],
            'amount': amount,
            'base_amount': amount,
            'fx_rate': 1.0,
            'description': 'Expense $e',
            'category': 'groceries',
            'currency': 'EUR',
            'notes': '',
            'date': _iso(date),
            'created_at': _iso(date),
            'updated_at': _iso(date),
            'splits': [
              for (final (k, m) in members.indexed)
                {
                  'id': '${expenseId(e)}-$k',
                  'expense_id': expenseId(e),
                  'user_id': m,
                  'amount': amount ~/ members.length,
                  'is_settled': false,
                  'created_at': _iso(date),
                },
            ],
          };
        }(),
    ];
  }

  /// Fills [db] with what this phone holds after two years; returns the
  /// number of rows written.
  static Future<int> seed(AppDatabase db) async {
    final random = Random(66);
    var rows = 0;
    await db.batch((b) {
      // Household grocery vocabulary: canonicals with two aliases each.
      for (var i = 0; i < canonicals; i++) {
        b.insert(
          db.canonicalItemsTable,
          CanonicalItemsTableCompanion.insert(
            id: canonicalId(i),
            groupId: groupId,
            nameEn: Value(canonicalName(i)),
            category: Value('cat${i % 12}'),
            createdAt: start,
            updatedAt: start,
          ),
        );
        for (var a = 0; a < 2; a++) {
          b.insert(
            db.itemAliasesTable,
            ItemAliasesTableCompanion.insert(
              id: 'alias-$i-$a',
              groupId: groupId,
              canonicalItemId: canonicalId(i),
              aliasText:
                  '${canonicalName(i).toLowerCase()}${a == 0 ? '' : ' bio'}',
              createdAt: start,
              updatedAt: start,
            ),
          );
          rows++;
        }
        rows++;
      }
      for (final list in listsJson) {
        b.insert(
          db.listsTable,
          ListsTableCompanion.insert(
            id: list['id'] as String,
            groupId: list['group_id'] as String,
            name: list['name'] as String,
            type: list['type'] as String,
            itemCount: Value(list['item_count'] as int),
            itemPreviewJson: Value(jsonEncode(list['item_preview'])),
            createdAt: start,
            updatedAt: now,
          ),
        );
        rows++;
        for (final item in (list['items'] as List).cast<Map>()) {
          b.insert(
            db.listItemsTable,
            ListItemsTableCompanion.insert(
              id: item['id'] as String,
              listId: item['list_id'] as String,
              name: item['name'] as String,
              quantity: (item['quantity'] as int).toDouble(),
              unit: '',
              checked: item['checked'] as bool,
              position: item['position'] as int,
              canonicalItemId: Value(item['canonical_item_id'] as String),
              addedBy: Value(item['added_by'] as String),
              createdAt: DateTime.parse(item['created_at'] as String),
              updatedAt: now,
            ),
          );
          rows++;
        }
      }
      // Two years of purchases, a few staples bought far more often.
      for (var p = 0; p < purchases; p++) {
        final c = (pow(random.nextDouble(), 2.2) * canonicals).floor();
        b.insert(
          db.purchaseHistoryTable,
          PurchaseHistoryTableCompanion.insert(
            id: 'purchase-$p',
            groupId: groupId,
            canonicalItemId: Value(canonicalId(c)),
            listItemId: Value(itemId(1 + p % 13, p % 30)),
            purchasedAt: start.add(Duration(minutes: p * 131)),
          ),
        );
        rows++;
      }
      // Bought-together pairs among the 120 most bought.
      for (var a = 0; a < 120; a++) {
        for (var k = 1; k <= 25; k++) {
          final other = (a + k * 3) % 120;
          if (other <= a) continue;
          b.insert(
            db.itemCooccurrenceTable,
            ItemCooccurrenceTableCompanion.insert(
              groupId: groupId,
              itemAId: canonicalId(a),
              itemBId: canonicalId(other),
              count: Value(1 + random.nextInt(40)),
              lastSeenAt: now.subtract(Duration(days: random.nextInt(60))),
            ),
          );
          rows++;
        }
      }
      // Words never linked to the catalog, tallied on this device.
      for (var w = 0; w < 300; w++) {
        b.insert(
          db.localItemSignalsTable,
          LocalItemSignalsTableCompanion.insert(
            groupId: groupId,
            normalizedName: 'word $w',
            displayName: 'Word $w',
            count: Value(1 + w % 3),
            firstSeen: start,
            lastSeen: now,
          ),
        );
        rows++;
      }
      for (final e in expensesJson) {
        final date = DateTime.parse(e['date'] as String);
        b.insert(
          db.expensesTable,
          ExpensesTableCompanion.insert(
            id: e['id'] as String,
            groupId: groupId,
            payerId: e['payer_id'] as String,
            amount: e['amount'] as int,
            baseAmount: Value(e['base_amount'] as int),
            description: e['description'] as String,
            category: e['category'] as String,
            currency: 'EUR',
            notes: '',
            date: date,
            createdAt: date,
            updatedAt: Value(date),
            splitsJson: Value(jsonEncode(e['splits'])),
          ),
        );
        rows++;
      }
    });
    await db.upsertPinwallPosts(
      groupId: groupId,
      postsJson: jsonEncode(postsJson),
    );
    return rows + 1;
  }
}

typedef H = TwoYearHousehold;

/// The household's server after two years: every list, a paged expense
/// history and a paged pinwall, on top of the offline harness's routes.
class ScaleServer extends HouseholdServer {
  ScaleServer() {
    items
      ..clear()
      ..addEntries([
        for (final item in (H.listsJson.first['items'] as List).cast<Map>())
          MapEntry(item['id'] as String, item.cast<String, dynamic>()),
      ]);
  }

  static List<T> _page<T>(List<T> all, RequestOptions r) {
    final q = r.uri.queryParameters;
    final offset = int.tryParse(q['offset'] ?? '') ?? 0;
    final limit = int.tryParse(q['limit'] ?? '') ?? 50;
    return all.skip(offset).take(limit).toList();
  }

  static Map<String, dynamic> _withoutItems(Map<String, dynamic> list) =>
      {...list}..remove('items');

  @override
  Map<String, FakeRoute> routes() => {
        ...super.routes(),
        'GET /lists': (r) => FakeReply.ok(
              _page([
                for (final l in H.listsJson)
                  if (l['group_id'] == r.uri.queryParameters['group_id'])
                    _withoutItems(l),
              ], r),
            ),
        for (final list in H.listsJson.skip(1)) ...{
          'GET /lists/${list['id']}': (_) => FakeReply.ok(_withoutItems(list)),
          'GET /lists/${list['id']}/items': (r) =>
              FakeReply.ok(_page((list['items'] as List).cast<Map>(), r)),
          'GET /lists/${list['id']}/item-photos': (_) => const FakeReply.ok([]),
        },
        'GET /lists/${H.bigListId}/items': (r) =>
            FakeReply.ok(_page(items.values.toList(), r)),
        'GET /expenses': (r) => FakeReply.ok(_page(H.expensesJson, r)),
        'GET /pinwall/posts': (r) => FakeReply.ok(_page(H.postsJson, r)),
        'GET /groups/${Household.groupId}/home': (_) => FakeReply.ok({
              'group': group,
              'activities': const [],
              'pinwall_posts': H.postsJson.take(30).toList(),
              'today_meals': const [],
            }),
      };
}
