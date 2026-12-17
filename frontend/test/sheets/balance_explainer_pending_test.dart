import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' hide Split;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/finance_models.dart' as api;
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/sheets/balance_explainer_sheet.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;

import '../support/fakes.dart';

// "How your balance adds up" ends on the balance the server last sent. An
// edit, delete or payment answer still queued on this device is not in it
// yet. The lines are the balance as the server counts it, and the change
// shows on its own line, "Not counted until it syncs"; the difference is
// never passed off as an "Earlier expenses and payments" line.

const _g = 'g';

api.Expense _expense(String id, String payer, int amount, Map<String, int> owed,
        DateTime date) =>
    api.Expense(
      id: id,
      groupId: _g,
      payerId: payer,
      amount: amount,
      baseAmount: amount,
      fxRate: 1,
      description: id,
      category: 'other',
      currency: 'EUR',
      notes: '',
      date: date,
      createdAt: date,
      updatedAt: date,
      splits: [
        for (final e in owed.entries)
          api.Split(
              id: '$id-${e.key}',
              expenseId: id,
              userId: e.key,
              amount: e.value,
              isSettled: false,
              createdAt: date),
      ],
    );

class _Money extends FakeFinanceService {
  // Sam paid dinner (me -15), I paid bread (me +5), and Sam's payment of 4
  // to me waits for my answer: the balance is -10.
  final expenses = [
    _expense('Dinner', 'sam', 3000, {'me': 1500, 'sam': 1500},
        DateTime.utc(2026, 12, 2)),
    _expense('Bread', 'me', 1000, {'me': 500, 'sam': 500},
        DateTime.utc(2026, 12, 1)),
  ];

  @override
  Future<List<api.Expense>> listExpenses(String groupId,
          {int limit = 50, int offset = 0}) async =>
      offset == 0 ? expenses : const [];

  @override
  Future<api.FinanceSummary> getFinanceSummary(String groupId) async =>
      const api.FinanceSummary(balances: [
        api.BalanceEntry(
            userId: 'me', displayName: 'Mo', paid: 0, owed: 0, total: -1000),
      ], reimbursements: []);
}

void main() {
  late AppDatabase db;
  late FinanceRepository repo;

  setUp(() async {
    db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    final remote = _Money()
      ..settlements = [
        api.Settlement(
          id: 'pay-1',
          groupId: _g,
          fromUserId: 'sam',
          toUserId: 'me',
          amount: 400,
          status: api.SettlementStatus.pending,
          createdBy: 'sam',
          createdAt: DateTime.utc(2026, 12, 3),
        ),
      ];
    repo = FinanceRepository(db: db, remote: remote, autoSync: false);
    await repo.refreshGroup(_g);
    await repo.loadSettlements(_g);
  });
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [financeRepositoryProvider.overrideWith((ref) async => repo)],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: BalanceExplainerSheet(
              groupId: _g,
              userId: 'me',
              currency: 'EUR',
              labels: {'me': 'Mo', 'sam': 'Sam'},
            ),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
  }

  testWidgets('an unsynced edit shows as a change, not an earlier line',
      (tester) async {
    await tester.runAsync(() => repo.updateExpenseOfflineFirst(
        'Dinner', const api.UpdateExpenseRequest(amount: 4000)));
    await pump(tester);

    expect(find.text('Earlier expenses and payments'), findsNothing);
    expect(find.text('−€15.00'), findsOneWidget,
        reason: 'dinner as the balance counts it');
    expect(find.text('−€5.00'), findsOneWidget, reason: 'the edit, waiting');
    expect(find.text('Not counted until it syncs'), findsOneWidget);
    expect(find.text('€10.00'), findsOneWidget);
  });

  testWidgets('an unsynced delete shows as a change, not an earlier line',
      (tester) async {
    await tester.runAsync(() => repo.deleteExpenseOfflineFirst('Bread'));
    await pump(tester);

    expect(find.text('Earlier expenses and payments'), findsNothing);
    expect(find.text('+€5.00'), findsOneWidget,
        reason: 'bread as the balance counts it');
    expect(find.text('−€5.00'), findsOneWidget, reason: 'the delete, waiting');
    expect(find.text('Not counted until it syncs'), findsOneWidget);
  });

  testWidgets('an unsynced confirm shows as a change, not an earlier line',
      (tester) async {
    await tester.runAsync(
        () => repo.respondToSettlementOfflineFirst(_g, 'pay-1', approve: true));
    await pump(tester);

    expect(find.text('Earlier expenses and payments'), findsNothing);
    expect(find.text('−€4.00'), findsOneWidget, reason: 'the confirm, waiting');
    expect(find.text('Not counted until it syncs'), findsOneWidget);
  });
}
