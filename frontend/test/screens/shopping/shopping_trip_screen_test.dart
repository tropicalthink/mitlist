import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show DatabaseConnection, TableUpdate, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/moments/ink_makers.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/models/finance_models.dart' show Expense;
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/utils/thread_ledger.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/services/list_service.dart';
import 'package:mitlist/screens/shopping/shopping_trip_screen.dart';
import 'package:mitlist/services/sync_scheduler.dart';
import 'package:mitlist/sheets/expense_creation_sheet.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/list/list_item_line.dart';
import 'package:mitlist/widgets/odometer.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _gid = '11111111-1111-1111-1111-111111111111';
const _l1 = '44444444-4444-4444-4444-444444444444';
const _l2 = '55555555-5555-5555-5555-555555555555';

/// Records what the trip tells the household ("shopping now").
class _Presence implements ListService {
  final said = <String>[];
  @override
  Future<void> shopNow(String groupId, List<String> listIds) async =>
      said.add('shop $groupId ${listIds.join(',')}');
  @override
  Future<void> doneShopping(String groupId) async => said.add('done $groupId');
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<dynamic>.value(null);
}

/// The trip's lists and items as the local cache holds them; ticks write
/// through to it, the way the offline-first repository does.
class _Repo implements ListRepository {
  _Repo(this.items);

  final Map<String, List<ListItem>> items;
  final List<(String, bool)> writes = [];
  Error? failWith;

  /// Lines made here that have synced: their id then, their id now.
  final Map<String, String> synced = {};

  @override
  String resolveListId(String listId) => listId;

  @override
  String resolveItemId(String itemId) => synced[itemId] ?? itemId;

  /// The create of [from] lands: its row is now [to].
  void sync(String from, String to) {
    synced[from] = to;
    for (final list in items.values) {
      final i = list.indexWhere((e) => e.id == from);
      if (i < 0) continue;
      list[i] = _item(to, list[i].name,
          checked: list[i].checked,
          priceCents: list[i].priceCents,
          coveredBy: list[i].generatedExpenseId);
    }
  }

  @override
  Future<List<ItemList>> getListsByGroupOnce(String groupId) async => [
        ItemList(
          id: _l1,
          groupId: _gid,
          name: 'Groceries',
          type: 'shopping',
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 1),
        ),
        if (items.containsKey(_l2))
          ItemList(
            id: _l2,
            groupId: _gid,
            name: 'Summer party',
            type: 'shopping',
            createdAt: DateTime.utc(2026, 6, 1),
            updatedAt: DateTime.utc(2026, 6, 1),
          ),
      ];

  @override
  Future<List<ListItem>> getItemsByListOnce(String listId) async =>
      items[listId] ?? const [];

  @override
  Future<void> refreshShoppingTrip(String groupId, List<String> ids) async {}

  @override
  Future<ListItem> updateItemOfflineFirst(
    String listId,
    String itemId,
    UpdateListItemRequest req,
  ) async {
    if (failWith case final error?) throw error;
    writes.add((itemId, req.checked!));
    final list = items[listId]!;
    final i = list.indexWhere((e) => e.id == itemId);
    list[i] = _item(itemId, list[i].name,
        checked: req.checked!,
        priceCents: list[i].priceCents,
        coveredBy: list[i].generatedExpenseId);
    return list[i];
  }

  @override
  Future<int> withdrawQueuedPurchases(Iterable<String> itemIds,
          {required DateTime since}) async =>
      0;

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<dynamic>.value(0);
}

ListItem _item(String id, String name,
        {bool checked = false,
        int? priceCents,
        int position = 0,
        String? coveredBy,
        String? canonicalItemId}) =>
    ListItem(
      id: id,
      listId: _l1,
      name: name,
      canonicalItemId: canonicalItemId,
      quantity: 1,
      unit: '',
      checked: checked,
      priceCents: priceCents,
      generatedExpenseId: coveredBy,
      position: position,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

Expense _tripExpense() => Expense(
      id: 'e-trip',
      groupId: _gid,
      payerId: 'me',
      amount: 249,
      baseAmount: 249,
      fxRate: 1,
      description: 'Groceries',
      category: 'groceries',
      currency: 'EUR',
      notes: '',
      date: DateTime.utc(2026, 12, 20),
      createdAt: DateTime.utc(2026, 12, 20),
    );

/// With [navigator], the trip is opened over another screen.
Future<_Repo> _open(WidgetTester tester,
    {GlobalKey<NavigatorState>? navigator,
    bool ownNavigator = false,
    SyncScheduler? scheduler,
    int? milkPriceCents,
    List<ListItem>? items,
    List<ListItem>? partyItems,
    String? startListId,
    _Presence? presence,
    Locale? locale,
    double width = 390,
    Future<void> Function(AppDatabase db)? seed,
    List<Override> overrides = const [],
    Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  tester.view.physicalSize = Size(width * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final db = AppDatabase(
    DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true),
  );
  addTearDown(db.close);
  await seed?.call(db);
  final repo = _Repo({
    _l1: items ??
        [
          _item('a', 'Milk', priceCents: milkPriceCents),
          _item('b', 'Eggs'),
        ],
    if (partyItems != null) _l2: partyItems,
  });
  await tester.pumpWidget(ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      grocerySeedProvider.overrideWith((ref) async {}),
      listRepositoryProvider.overrideWith((ref) async => repo),
      listServiceProviderAsync
          .overrideWith((ref) async => presence ?? _Presence()),
      if (scheduler != null) syncSchedulerProvider.overrideWithValue(scheduler),
      ...overrides,
      cachedGroupsProvider.overrideWith((ref) async => [
            Group(
              id: _gid,
              name: 'Flat 4B',
              isPersonal: false,
              memberCount: 2,
              createdAt: DateTime.utc(2026, 1, 1),
              updatedAt: DateTime.utc(2026, 1, 1),
            ),
          ]),
    ],
    child: MaterialApp(
      theme: MitlistTheme.light,
      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      navigatorKey: navigator,
      home: navigator == null
          ? ShoppingTripScreen(startListId: startListId)
          : const Scaffold(body: Text('Home')),
    ),
  ));
  if (navigator != null) {
    unawaited(navigator.currentState!.push<void>(MaterialPageRoute(
        builder: (_) => ownNavigator
            ? Navigator(
                onGenerateRoute: (_) => MaterialPageRoute(
                    builder: (_) => const ShoppingTripScreen()))
            : const ShoppingTripScreen())));
  }
  await _settle(tester);
  return repo;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

List<ListItem> _weekShop() => [
      _item('a', 'Milk', position: 0),
      _item('b', 'Bread', position: 1),
      _item('c', 'Apples', position: 2),
    ];

double _top(WidgetTester tester, String name) =>
    tester.getTopLeft(find.text(name)).dy;

void main() {
  group('with several lists', () {
    final party = [_item('p', 'Charcoal'), _item('q', 'Napkins')];

    testWidgets('a trip started from one is that list, the others fold',
        (tester) async {
      final presence = _Presence();
      await _open(tester,
          partyItems: party, startListId: _l1, presence: presence);

      expect(find.text('Milk'), findsOneWidget);
      expect(find.text('Charcoal'), findsNothing);
      expect(find.text('On other lists'), findsOneWidget);
      expect(find.text('Summer party'), findsOneWidget);
      expect(find.textContaining('/ 2'), findsOneWidget);
      // Housemates hear of the list this person shops for, not of the party.
      expect(presence.said.where((s) => s.contains(_l2)), isEmpty);

      await tester.tap(find.text('Summer party'));
      await _settle(tester);

      expect(find.text('Charcoal'), findsOneWidget);
      expect(find.text('On other lists'), findsNothing);
      expect(find.textContaining('/ 4'), findsOneWidget);
      expect(_top(tester, 'Milk'), lessThan(_top(tester, 'Charcoal')));
    });

    testWidgets('started from none, all are along, the last used first',
        (tester) async {
      await _open(tester, partyItems: party);
      expect(find.text('On other lists'), findsNothing);
      expect(_top(tester, 'Charcoal'), lessThan(_top(tester, 'Milk')));

      // A tick on the other list does not swap them.
      await tester.tap(find.text('Milk'));
      await _settle(tester);
      expect(_top(tester, 'Charcoal'), lessThan(_top(tester, 'Milk')));
    });
  });

  group('two people in one shop', () {
    late AppDatabase db;
    // A housemate's change lands in the device's copy of the list.
    Future<void> lands(WidgetTester tester) async {
      db.notifyUpdates({TableUpdate.onTable(db.listItemsTable)});
      await _settle(tester);
    }

    ListItemLine line(WidgetTester tester, String name) => tester
        .widgetList<ListItemLine>(find.byType(ListItemLine))
        .singleWhere((l) => l.item.name == name);

    testWidgets(
        'a line the other one ticks is struck through here too, counts as '
        'got, and is not on my bill', (tester) async {
      final repo = await _open(tester,
          items: [
            _item('a', 'Milk', priceCents: 249),
            _item('b', 'Bread', priceCents: 320),
            _item('c', 'Eggs'),
          ],
          seed: (d) async => db = d,
          overrides: [currentUserIdProvider.overrideWith((ref) async => 'me')]);
      await tester.tap(find.text('Milk'));
      await _settle(tester);

      InkMakers.instance.note('b', 'sam');
      addTearDown(() => InkMakers.instance.note('b', null));
      repo.items[_l1]![1] = _item('b', 'Bread', priceCents: 320, checked: true);
      await lands(tester);
      expect(line(tester, 'Bread').checked, isTrue);
      expect(line(tester, 'Bread').ink?.own, isFalse);
      expect(find.textContaining('/ 3'), findsOneWidget);
      expect(tester.widget<MitlistOdometer>(find.byType(MitlistOdometer)).value,
          2);

      await tester.tap(find.byKey(const ValueKey('trip-finish')));
      await _settle(tester);
      expect(find.text('Bread'), findsNothing);
      expect(find.text('Eggs'), findsOneWidget);
      // The bar said two were got; the money is this person's own, so the
      // toast does not count one thing.
      expect(find.text(r'Trip done, $2.49 in the basket'), findsOneWidget);
      await tester.tap(find.text('Add expense'));
      await _settle(tester);
      final sheet = tester
          .widget<ExpenseCreationSheet>(find.byType(ExpenseCreationSheet));
      expect(sheet.listItemIds, ['a']);
      // A shop is groceries, whatever the list is called.
      expect(sheet.initialCategory, 'groceries');
    });

    testWidgets('what someone at home still adds is on the trip',
        (tester) async {
      final repo = await _open(tester, seed: (d) async => db = d);
      await tester.tap(find.text('Milk'));
      await _settle(tester);
      repo.items[_l1]!.add(_item('z', 'Butter', position: 9));
      await lands(tester);
      expect(find.text('Butter'), findsOneWidget);
      expect(line(tester, 'Milk').checked, isTrue);
    });

    testWidgets('a line they ticked by mistake can be opened again here',
        (tester) async {
      final repo = await _open(tester, seed: (d) async => db = d);
      InkMakers.instance.note('b', 'sam');
      repo.items[_l1]![1] = _item('b', 'Eggs', checked: true);
      await lands(tester);
      expect(line(tester, 'Eggs').checked, isTrue);
      await tester.tap(find.text('Eggs'));
      await lands(tester);
      expect(repo.writes, [('b', false)]);
      expect(line(tester, 'Eggs').checked, isFalse);
    });
  });

  group('shopping now', () {
    testWidgets('opening the trip tells the household, finishing ends it',
        (tester) async {
      final presence = _Presence();
      await _open(tester, presence: presence);
      expect(presence.said, ['shop $_gid $_l1']);

      await tester.tap(find.text('Milk'));
      await _settle(tester);
      await tester.tap(find.text('Finish trip'));
      await _settle(tester);
      expect(presence.said.last, 'done $_gid');
      expect(presence.said.where((s) => s.startsWith('done')), hasLength(1));
    });

    testWidgets('leaving the trip ends it', (tester) async {
      final presence = _Presence();
      await _open(tester, presence: presence);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(presence.said, ['shop $_gid $_l1', 'done $_gid']);
    });
  });

  group('the walk', () {
    testWidgets('a trip ticked in walking order teaches it', (tester) async {
      await _open(tester, items: _weekShop());
      for (final name in ['Apples', 'Bread', 'Milk']) {
        await tester.tap(find.text(name));
        await tester.pump();
      }
      await tester.tap(find.text('Finish trip'));
      await _settle(tester);

      final prefs = await SharedPreferences.getInstance();
      final walk = jsonDecode(prefs.getString('store_walk:$_gid')!) as Map;
      expect(walk['produce'], lessThan(walk['bakery'] as num));
      expect(walk['bakery'], lessThan(walk['dairy'] as num));
    });

    testWidgets('the next trip reads in the learned order', (tester) async {
      await _open(tester, items: _weekShop(), prefs: {
        'store_walk:$_gid':
            jsonEncode({'produce': 0.0, 'bakery': 0.5, 'dairy': 1.0}),
      });

      expect(_top(tester, 'Apples'), lessThan(_top(tester, 'Bread')));
      expect(_top(tester, 'Bread'), lessThan(_top(tester, 'Milk')));
    });

    testWidgets('with nothing learned the list keeps its own order',
        (tester) async {
      await _open(tester, items: _weekShop());

      expect(_top(tester, 'Milk'), lessThan(_top(tester, 'Bread')));
      expect(_top(tester, 'Bread'), lessThan(_top(tester, 'Apples')));
    });
  });

  testWidgets('finishing a priced trip opens the expense with its total',
      (tester) async {
    await _open(tester, milkPriceCents: 249);

    await tester.tap(find.text('Milk'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('trip-finish')));
    await _settle(tester);
    await tester.tap(find.text('Add expense'));
    await _settle(tester);

    final sheet =
        tester.widget<ExpenseCreationSheet>(find.byType(ExpenseCreationSheet));
    expect(sheet.initialAmount, '2.49');
    expect(sheet.initialDescription, 'Groceries');
  });

  // Plan 072: the trip's expense pays for its priced lines (the server marks
  // them, which links the expense to the list), and Money's balance says
  // where it came from, as after "Split this shop".
  testWidgets('a trip expense names its priced lines and its shop',
      (tester) async {
    await _open(tester,
        milkPriceCents: 249,
        overrides: [currentUserIdProvider.overrideWith((ref) async => 'me')]);

    await tester.tap(find.text('Milk'));
    await tester.tap(find.text('Eggs'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('trip-finish')));
    await _settle(tester);
    await tester.tap(find.text('Add expense'));
    await _settle(tester);

    final sheet =
        tester.widget<ExpenseCreationSheet>(find.byType(ExpenseCreationSheet));
    expect(sheet.listItemIds, ['a']);
    sheet.onCreated!(_tripExpense());
    await _settle(tester);
    final note = ShopThreadNote.read(await SharedPreferences.getInstance(),
        userId: 'me', groupId: _gid, now: DateTime.now());
    expect(note?.expenseId, 'e-trip');
    expect(note?.listName, 'Groceries');
  });

  // "Generate expense" charges every priced line, ticked or not: ticked on a
  // trip later, those are bought but already paid for.
  group('lines an expense already covers', () {
    Future<ExpenseCreationSheet> finish(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('trip-finish')));
      await _settle(tester);
      await tester.tap(find.text('Add expense'));
      await _settle(tester);
      return tester
          .widget<ExpenseCreationSheet>(find.byType(ExpenseCreationSheet));
    }

    testWidgets('are left out of the total and the expense', (tester) async {
      await _open(tester, items: [
        _item('a', 'Milk', priceCents: 249, coveredBy: 'e1'),
        _item('b', 'Bread', priceCents: 320),
      ]);
      await tester.tap(find.text('Milk'));
      await tester.tap(find.text('Bread'));
      await _settle(tester);
      expect(find.textContaining('5.69'), findsNothing);
      expect(find.textContaining('3.20'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('trip-finish')));
      await _settle(tester);
      expect(find.textContaining('5.69'), findsNothing);
      await tester.tap(find.text('Add expense'));
      await _settle(tester);
      final sheet = tester
          .widget<ExpenseCreationSheet>(find.byType(ExpenseCreationSheet));
      expect(sheet.initialAmount, '3.20');
      expect(sheet.listItemIds, ['b']);
    });

    testWidgets('all covered: only what was bought, and no amount',
        (tester) async {
      await _open(tester, items: [
        _item('a', 'Milk', priceCents: 249, coveredBy: 'e1'),
        _item('b', 'Eggs'),
      ]);
      await tester.tap(find.text('Milk'));
      await tester.tap(find.text('Eggs'));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('trip-finish')));
      await _settle(tester);
      final l10n =
          AppLocalizations.of(tester.element(find.byType(ShoppingTripScreen)))!;
      expect(
          find.text(l10n.momentTripFinishedNoTotal(2)).evaluate().length +
              find.text(l10n.shoppingTripItemsDone(2)).evaluate().length,
          1,
          reason: 'both lines were bought');
      await tester.tap(find.text('Add expense'));
      await _settle(tester);
      final sheet = tester
          .widget<ExpenseCreationSheet>(find.byType(ExpenseCreationSheet));
      expect(sheet.initialAmount, isNull);
      expect(sheet.listItemIds, isEmpty);
    });

    testWidgets('one a housemate charged during the trip counts as covered',
        (tester) async {
      final repo = await _open(tester, items: [
        _item('a', 'Milk', priceCents: 249),
        _item('b', 'Bread', priceCents: 320),
      ]);
      await tester.tap(find.text('Milk'));
      await tester.tap(find.text('Bread'));
      await _settle(tester);
      // Their "Generate expense" reaches this phone's copy of the list.
      final rows = repo.items[_l1]!;
      rows[0] =
          _item('a', 'Milk', checked: true, priceCents: 249, coveredBy: 'e1');

      final sheet = await finish(tester);
      expect(sheet.initialAmount, '3.20');
      expect(sheet.listItemIds, ['b']);
    });
  });

  // Lines typed on the list a moment ago reach the server while the trip is
  // open, and with it get another id.
  testWidgets('a ticked line that syncs stays in the basket', (tester) async {
    final repo = await _open(tester, items: [
      _item('local-1', 'Milk', priceCents: 249),
      _item('b', 'Eggs', position: 1),
    ]);
    await tester.tap(find.text('Milk'));
    await _settle(tester);

    repo.sync('local-1', 's-1');
    await tester.fling(find.text('Eggs'), const Offset(0, 400), 1000);
    await _settle(tester);

    expect(find.text('Milk'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('trip-finish')));
    await _settle(tester);
    await tester.tap(find.text('Add expense'));
    await _settle(tester);
    final sheet =
        tester.widget<ExpenseCreationSheet>(find.byType(ExpenseCreationSheet));
    expect(sheet.initialAmount, '2.49');
    expect(sheet.listItemIds, ['s-1']);
  });

  testWidgets('"Add expense" still works after leaving the trip',
      (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await _open(tester,
        milkPriceCents: 249,
        navigator: navigator,
        overrides: [currentUserIdProvider.overrideWith((ref) async => 'me')]);
    await tester.tap(find.text('Milk'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('trip-finish')));
    await tester.pump(const Duration(milliseconds: 600));
    navigator.currentState!.pop();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(ShoppingTripScreen), findsNothing);

    await tester.tap(find.text('Add expense'));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    final sheet =
        tester.widget<ExpenseCreationSheet>(find.byType(ExpenseCreationSheet));
    expect(sheet.initialAmount, '2.49');
    sheet.onCreated!(_tripExpense());
    await _settle(tester);
    final note = ShopThreadNote.read(await SharedPreferences.getInstance(),
        userId: 'me', groupId: _gid, now: DateTime.now());
    expect(note?.expenseId, 'e-trip');
  });

  // Signed out right after the trip: the screens it opened over are gone.
  testWidgets('"Add expense" does nothing once the app around it is gone',
      (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await _open(tester,
        milkPriceCents: 249, navigator: navigator, ownNavigator: true);
    await tester.tap(find.text('Milk'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('trip-finish')));
    await tester.pump(const Duration(milliseconds: 600));
    navigator.currentState!.pop();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    await tester.tap(find.text('Add expense'));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.byType(ExpenseCreationSheet), findsNothing);
  });

  // The sheet reads the amount as the device's keyboard types it: "2.49"
  // was read as 249 on a German phone.
  testWidgets('on a German device the trip total takes a comma',
      (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('de', 'DE');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await _open(tester, milkPriceCents: 249);

    await tester.tap(find.text('Milk'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('trip-finish')));
    await _settle(tester);
    await tester.tap(find.text('Add expense'));
    await _settle(tester);

    final sheet =
        tester.widget<ExpenseCreationSheet>(find.byType(ExpenseCreationSheet));
    expect(sheet.initialAmount, '2,49');
  });

  testWidgets('finishing a trip without prices still offers the expense',
      (tester) async {
    await _open(tester);

    await tester.tap(find.text('Milk'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('trip-finish')));
    await _settle(tester);
    // Plan 072: the trip's close speaks while the day's words allow.
    expect(find.text("That's the shop: one thing."), findsOneWidget);
    await tester.tap(find.text('Add expense'));
    await _settle(tester);

    final sheet =
        tester.widget<ExpenseCreationSheet>(find.byType(ExpenseCreationSheet));
    expect(sheet.initialAmount, isNull);
    expect(sheet.initialDescription, 'Groceries');
  });

  testWidgets('a tick is saved the moment it is made', (tester) async {
    final repo = await _open(tester);

    await tester.tap(find.text('Milk'));
    await _settle(tester);

    expect(repo.writes, [('a', true)]);
    // It stays on the trip, ticked, so a mis-tap can be taken back…
    expect(find.text('Milk'), findsOneWidget);

    await tester.tap(find.text('Milk'));
    await _settle(tester);

    // …and taking it back is saved too.
    expect(repo.writes, [('a', true), ('a', false)]);
  });

  testWidgets(
      'the trip never holds the outbox: its ticks go out with the normal '
      'sync session, not when the person leaves', (tester) async {
    // Only the list detail screen holds the outbox; the trip's ticks must
    // keep reaching housemates while the shopper is still in the shop.
    final scheduler = SyncScheduler();
    var holds = 0;
    scheduler.addHoldListener((held) {
      if (held) holds++;
    });
    final repo = await _open(tester, scheduler: scheduler);

    await tester.tap(find.text('Milk'));
    await _settle(tester);

    expect(repo.writes, [('a', true)]);
    expect(holds, 0);
    expect(scheduler.isHeld, isFalse);
  });

  testWidgets('a tick that cannot be saved is undone and says so',
      (tester) async {
    final repo = await _open(tester);
    repo.failWith = StateError('disk full');

    await tester.tap(find.text('Eggs'));
    await _settle(tester);

    expect(find.byType(SnackBar), findsOneWidget);
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    expect(
      find.text(l10n.shoppingTripBasketBar(2, '')),
      findsOneWidget,
    );
  });

  testWidgets('finishing writes nothing more and clears the ticked lines',
      (tester) async {
    final repo = await _open(tester);

    await tester.tap(find.text('Milk'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('trip-finish')));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 3));

    expect(repo.writes, [('a', true)]);
    expect(find.text('Milk'), findsNothing);
    expect(find.text('Eggs'), findsOneWidget);
  });

  testWidgets(
      'finishing folds the ticked lines away where they are, '
      'with one quiet toast and no stamp', (tester) async {
    await _open(tester);

    await tester.tap(find.text('Milk'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('trip-finish')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));

    // Mid-fold: the line is still there and still ticked, not flipped back.
    expect(find.text('Milk'), findsOneWidget);
    // No rotated "Done" stamp over the screen; the toast says it.
    expect(find.text('Done'), findsNothing);

    await _settle(tester);
    expect(find.text('Milk'), findsNothing);
    expect(find.text('Eggs'), findsOneWidget);
    // Plan 072: the trip's close speaks while the day's words allow.
    expect(find.text("That's the shop: one thing."), findsOneWidget);
  });

  testWidgets('with reduced motion the finished lines leave at once',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _open(tester);

    await tester.tap(find.text('Milk'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('trip-finish')));
    await tester.pump();
    await tester.pump();

    expect(find.text('Milk'), findsNothing);
    expect(find.text('Eggs'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  group('aisle names', () {
    testWidgets(
        "a shipped aisle reads in the reader's language, the household's own as written",
        (tester) async {
      Future<void> seed(AppDatabase db) => db.upsertStoreAisles([
            for (final (group, item, aisle, sort) in [
              (kGlobalGroupId, 'apple', 'Fresh Produce', 1),
              (_gid, 'milk', 'Regal 3', 2),
            ])
              StoreAislesTableCompanion.insert(
                id: '$group-$item',
                groupId: group,
                storeId: const Value('en_tesco'),
                canonicalItemId: item,
                aisle: Value(aisle),
                sortOrder: Value(sort),
                createdAt: DateTime.utc(2026),
                updatedAt: DateTime.utc(2026),
              ),
          ]);
      await _open(
        tester,
        locale: const Locale('de'),
        width: 360,
        seed: seed,
        prefs: {'selected_store_id': 'en_tesco'},
        items: [
          _item('a', 'Äpfel', canonicalItemId: 'apple'),
          _item('b', 'Milch', canonicalItemId: 'milk', position: 1),
        ],
      );

      expect(find.text('Obst und Gemüse'), findsOneWidget);
      expect(find.text('Fresh Produce'), findsNothing);
      expect(find.text('Regal 3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
