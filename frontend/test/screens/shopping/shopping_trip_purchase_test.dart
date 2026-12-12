import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/screens/shopping/shopping_trip_screen.dart';
import 'package:mitlist/sheets/expense_creation_sheet.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fakes.dart';

const _gid = '11111111-1111-1111-1111-111111111111';
const _lid = 'l1';

/// The real offline-first repository over an in-memory cache, with no server
/// to refresh from.
class _OfflineRepo extends ListRepository {
  _OfflineRepo(AppDatabase db)
      : super(db: db, remote: FakeListService(), autoSync: false);

  @override
  Future<int> refreshLists(String groupId,
          {int limit = 200, int offset = 0}) async =>
      0;

  @override
  Future<void> refreshShoppingTrip(
      String groupId, List<String> listIds) async {}
}

Future<AppDatabase> _open(
  WidgetTester tester, {
  String currency = 'EUR',
  int? milkPriceCents,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final db = AppDatabase(
    drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true),
  );
  addTearDown(db.close);
  final now = DateTime.utc(2026, 1, 1);
  await db.upsertListsRows([
    ListsTableCompanion(
      id: const drift.Value(_lid),
      groupId: const drift.Value(_gid),
      name: const drift.Value('Groceries'),
      type: const drift.Value('shopping'),
      createdAt: drift.Value(now),
      updatedAt: drift.Value(now),
    ),
  ]);
  await db.upsertCanonicalItems([
    CanonicalItemsTableCompanion.insert(
      id: 'milk',
      groupId: '__global__',
      nameEn: const drift.Value('milk'),
      isGlobal: const drift.Value(true),
      createdAt: now,
      updatedAt: now,
    ),
  ]);
  await db.upsertListItemsRows([
    ListItemsTableCompanion(
      id: const drift.Value('a'),
      listId: const drift.Value(_lid),
      name: const drift.Value('Milk'),
      canonicalItemId: const drift.Value('milk'),
      quantity: const drift.Value(1.0),
      unit: const drift.Value(''),
      checked: const drift.Value(false),
      priceCents: drift.Value(milkPriceCents),
      position: const drift.Value(0),
      createdAt: drift.Value(now),
      updatedAt: drift.Value(now),
    ),
  ]);
  final repo = _OfflineRepo(db);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      grocerySeedProvider.overrideWith((ref) async {}),
      listRepositoryProvider.overrideWith((ref) async => repo),
      cachedGroupsProvider.overrideWith((ref) async => [
            Group(
              id: _gid,
              name: 'Flat 4B',
              isPersonal: false,
              memberCount: 2,
              currency: currency,
              createdAt: now,
              updatedAt: now,
            ),
          ]),
    ],
    child: MaterialApp(
      theme: MitlistTheme.light,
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
  return db;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  // A mis-tap taken back on the trip still counted milk as bought: the
  // purchase history, the household's restock rhythm and the server's count.
  testWidgets('a tick taken back on the trip is not a purchase',
      (tester) async {
    final db = await _open(tester);

    await tester.tap(find.text('Milk'));
    await _settle(tester);
    expect(await db.select(db.purchaseHistoryTable).get(), hasLength(1),
        reason: 'the tick is a purchase');

    await tester.tap(find.text('Milk'));
    await _settle(tester);

    expect(await db.select(db.purchaseHistoryTable).get(), isEmpty);
    final ops = await db.select(db.outboxOps).get();
    expect(ops.where((op) => op.type == 'recordPurchase'), isEmpty);
  });

  // A yen price has no cents: the expense opened as "500.00" yen.
  testWidgets('a trip priced in yen opens the expense without decimals',
      (tester) async {
    await _open(tester, currency: 'JPY', milkPriceCents: 50000);

    await tester.tap(find.text('Milk'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('trip-finish')));
    await _settle(tester);
    await tester.tap(find.text('Add expense'));
    await _settle(tester);

    final sheet =
        tester.widget<ExpenseCreationSheet>(find.byType(ExpenseCreationSheet));
    expect(sheet.initialAmount, '500');
  });
}
