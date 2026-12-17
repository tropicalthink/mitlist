import 'package:flutter/material.dart' hide Split;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/sheets/balance_explainer_sheet.dart';

void main() {
  Split split(String user, int amount) => Split(
        id: 's-$user',
        expenseId: 'e',
        userId: user,
        amount: amount,
        isSettled: false,
        createdAt: DateTime.utc(2026, 3, 1),
      );

  Expense expense(String name, String payer, int amount, Map<String, int> owed,
          DateTime date) =>
      Expense(
        id: name,
        groupId: 'g',
        payerId: payer,
        amount: amount,
        baseAmount: amount,
        fxRate: 1,
        description: name,
        category: 'other',
        currency: 'EUR',
        notes: '',
        date: date,
        createdAt: date,
        splits: [for (final e in owed.entries) split(e.key, e.value)],
      );

  Future<void> pump(WidgetTester tester, _Repo repo,
      {List<(String, int)> payments = const []}) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [financeRepositoryProvider.overrideWith((ref) async => repo)],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: BalanceExplainerSheet(
              groupId: 'g',
              userId: 'me',
              currency: 'EUR',
              labels: const {'me': 'Mo', 'sam': 'Sam', 'ana': 'Ana'},
              payments: payments,
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('lists what moved the balance and ends on the balance',
      (tester) async {
    await pump(
      tester,
      _Repo(
        balance: -400,
        expenses: [
          expense('Dinner', 'sam', 3000, {'me': 1000, 'sam': 1000, 'ana': 1000},
              DateTime(2026, 3, 2)),
          expense('Bread', 'me', 1200, {'me': 600, 'sam': 600},
              DateTime(2026, 3, 1)),
        ],
      ),
    );

    expect(find.text('Dinner'), findsOneWidget);
    expect(find.text('Sam paid · Mar 2'), findsOneWidget);
    expect(find.text('−€10.00'), findsOneWidget);
    expect(find.text('Bread'), findsOneWidget);
    expect(find.text('You paid · Mar 1'), findsOneWidget);
    expect(find.text('+€6.00'), findsOneWidget);
    expect(find.text('You owe'), findsOneWidget);
    expect(find.text('€4.00'), findsOneWidget);
    expect(find.text('Earlier expenses and payments'), findsNothing,
        reason: 'the lines already add up to the balance');
  });

  testWidgets('a payment to someone you shared nothing with is explained',
      (tester) async {
    await pump(
      tester,
      _Repo(
        balance: -1000,
        expenses: [
          expense('Dinner', 'sam', 2000, {'me': 1000, 'sam': 1000},
              DateTime(2026, 3, 2)),
        ],
      ),
      payments: [('ana', 1000)],
    );

    expect(find.text('You pay Ana · €10.00'), findsOneWidget);
    expect(find.textContaining('Balances are pooled'), findsOneWidget);
  });

  testWidgets('a payment to the person you owe needs no explaining',
      (tester) async {
    await pump(
      tester,
      _Repo(
        balance: -1000,
        expenses: [
          expense('Dinner', 'sam', 2000, {'me': 1000, 'sam': 1000},
              DateTime(2026, 3, 2)),
        ],
      ),
      payments: [('sam', 1000)],
    );

    expect(find.textContaining('Balances are pooled'), findsNothing);
  });
}

class _Repo implements FinanceRepository {
  _Repo({required this.balance, this.expenses = const []});
  final int balance;
  final List<Expense> expenses;

  @override
  Future<List<Expense>> getExpensesByGroupOnce(String groupId) async =>
      expenses;

  @override
  Future<List<Settlement>> getSettlementsOnce(String groupId) async => [];

  @override
  Future<FinanceSummary?> getSummaryOnce(String groupId) async =>
      FinanceSummary(balances: [
        BalanceEntry(
            userId: 'me', displayName: 'Mo', paid: 0, owed: 0, total: balance),
      ], reimbursements: const []);

  @override
  Future<bool> isPendingExpense(String expenseId) async => false;

  @override
  Future<({Map<String, Expense> expenses, Map<String, Settlement> settlements})>
      countedBeforeQueuedChanges(String groupId) async =>
          (expenses: <String, Expense>{}, settlements: <String, Settlement>{});

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
