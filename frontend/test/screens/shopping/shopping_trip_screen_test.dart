import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/screens/shopping/shopping_trip_screen.dart';
import 'package:mitlist/services/sync_scheduler.dart';
import 'package:mitlist/sheets/expense_creation_sheet.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _gid = '11111111-1111-1111-1111-111111111111';

/// The trip's lists and items as the local cache holds them; ticks write
/// through to it, the way the offline-first repository does.
class _Repo implements ListRepository {
  _Repo(this.items);

  final Map<String, List<ListItem>> items;
  final List<(String, bool)> writes = [];
  Object? failWith;

  @override
  Future<List<ItemList>> getListsByGroupOnce(String groupId) async => [
        ItemList(
          id: 'l1',
          groupId: _gid,
          name: 'Groceries',
          type: 'shopping',
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 1),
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
        checked: req.checked!, priceCents: list[i].priceCents);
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
        {bool checked = false, int? priceCents}) =>
    ListItem(
      id: id,
      listId: 'l1',
      name: name,
      quantity: 1,
      unit: '',
      checked: checked,
      priceCents: priceCents,
      position: 0,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

Future<_Repo> _open(WidgetTester tester,
    {SyncScheduler? scheduler,
    int? milkPriceCents,
    bool reduceMotion = false}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final db = AppDatabase(
    DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true),
  );
  addTearDown(db.close);
  final repo = _Repo({
    'l1': [
      _item('a', 'Milk', priceCents: milkPriceCents),
      _item('b', 'Eggs'),
    ],
  });
  await tester.pumpWidget(ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      grocerySeedProvider.overrideWith((ref) async {}),
      listRepositoryProvider.overrideWith((ref) async => repo),
      if (scheduler != null) syncSchedulerProvider.overrideWithValue(scheduler),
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
      builder: reduceMotion
          ? (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!,
              )
          : null,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: const ShoppingTripScreen(),
    ),
  ));
  await _settle(tester);
  return repo;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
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
    expect(find.text('Trip done, 1 item'), findsOneWidget);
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

  // AGENTS.md: no celebrations outside the pinwall board, no offset shadows,
  // no heavy border, no extra tracking. The "Done" card fades in and out in
  // place: never turned or grown.
  testWidgets('the Done card is calm: no turn, no zoom, no heavy frame',
      (tester) async {
    await _open(tester);

    await tester.tap(find.text('Milk'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('trip-finish')));
    await tester.pump();
    for (final ms in [60, 120, 400]) {
      await tester.pump(Duration(milliseconds: ms));
      final done = find.text('Done');
      expect(done, findsOneWidget);
      for (final t in tester.widgetList<Transform>(
          find.ancestor(of: done, matching: find.byType(Transform)))) {
        final m = t.transform;
        expect(m.entry(0, 1), 0, reason: 'turned at ${ms}ms');
        expect(m.entry(0, 0), 1, reason: 'grown at ${ms}ms');
      }
      expect(tester.widget<Text>(done).style?.letterSpacing ?? 0, 0);
      final card = tester
          .widgetList<Container>(
              find.ancestor(of: done, matching: find.byType(Container)))
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .first;
      expect(card.boxShadow, isNull);
      expect((card.border as Border?)?.top.width ?? 0, lessThanOrEqualTo(1));
    }
    await _settle(tester);
    expect(find.text('Done'), findsNothing);
  });

  // AGENTS.md: exits are quicker than entrances, and with reduce motion
  // nothing fades. The Done card's fade out took as long as its fade in.
  Future<List<double>> doneCardOpacities(WidgetTester tester,
      {bool reduceMotion = false}) async {
    await _open(tester, reduceMotion: reduceMotion);
    await tester.tap(find.text('Milk'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('trip-finish')));
    await tester.pump();
    final opacities = <double>[];
    for (var i = 0; i < 400 && find.text('Done').evaluate().isNotEmpty; i++) {
      opacities.add(tester
          .widget<Opacity>(find
              .ancestor(of: find.text('Done'), matching: find.byType(Opacity))
              .first)
          .opacity);
      await tester.pump(const Duration(milliseconds: 10));
    }
    await _settle(tester);
    return opacities;
  }

  testWidgets('the Done card leaves quicker than it came', (tester) async {
    final opacities = await doneCardOpacities(tester);
    expect(find.text('Done'), findsNothing);
    final shown = opacities.indexWhere((o) => o >= 0.999);
    final leaving =
        opacities.length - 1 - opacities.lastIndexWhere((o) => o >= 0.999);
    expect(shown, greaterThan(0), reason: 'it fades in');
    expect(leaving, greaterThan(0), reason: 'it fades out');
    expect(leaving, lessThan(shown),
        reason: '${leaving * 10} ms out, ${shown * 10} ms in');
  });

  testWidgets('with reduce motion the Done card does not fade', (tester) async {
    final opacities = await doneCardOpacities(tester, reduceMotion: true);
    expect(opacities, isNotEmpty);
    expect(opacities.every((o) => o == 1), isTrue, reason: '$opacities');
    expect(find.text('Done'), findsNothing);
  });
}
