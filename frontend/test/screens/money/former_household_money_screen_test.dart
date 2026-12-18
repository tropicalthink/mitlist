import 'package:flutter/material.dart' hide Split;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/providers/external_calendar_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/screens/money/former_household_money_screen.dart';
import 'package:mitlist/services/finance_service.dart';
import 'package:mitlist/theme/theme.dart';

// A former member keeps their money with a household (D-82): what they owe
// and are owed, the expenses and payments they are in, and Settle up.
// Nothing else of the household.

const _home = '11111111-1111-1111-1111-111111111111';
const _me = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
const _sam = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
const _lea = 'cccccccc-cccc-cccc-cccc-cccccccccccc';

Split _split(String expense, String user, int amount) => Split(
      id: '$expense-$user',
      expenseId: expense,
      userId: user,
      amount: amount,
      isSettled: false,
      createdAt: DateTime(2026, 11, 1),
    );

class FakeFormerFinance implements FinanceService {
  final settled = <CreateSettlementRequest>[];
  final answered = <String>[];

  @override
  Future<FinanceSummary> getFinanceSummary(String groupId) async =>
      FinanceSummary(
        balances: const [
          BalanceEntry(
              userId: _me,
              displayName: 'Alex Moreau',
              paid: 0,
              owed: 1200,
              total: -1200),
          BalanceEntry(
              userId: _sam,
              displayName: 'Sam Rivera',
              paid: 2400,
              owed: 1200,
              total: 1200),
        ],
        reimbursements: settled.isEmpty
            ? const [
                ReimbursementSuggestion(
                  fromUserId: _me,
                  fromDisplayName: 'Alex Moreau',
                  toUserId: _sam,
                  toDisplayName: 'Sam Rivera',
                  amount: 1200,
                ),
              ]
            : const [],
      );

  @override
  Future<List<Expense>> listExpenses(String groupId,
          {int limit = 50, int offset = 0}) async =>
      [
        Expense(
          id: 'e1',
          groupId: _home,
          payerId: _sam,
          amount: 2400,
          baseAmount: 2400,
          description: 'Internet November',
          category: 'utilities',
          currency: 'EUR',
          date: DateTime(2026, 11, 3),
          createdAt: DateTime(2026, 11, 3),
          splits: [_split('e1', _me, 1200), _split('e1', _sam, 1200)],
        ),
        // Not theirs: never shown, whatever a server sends.
        Expense(
          id: 'e2',
          groupId: _home,
          payerId: _lea,
          amount: 900,
          baseAmount: 900,
          description: 'Lea and Sam’s takeaway',
          category: 'food',
          currency: 'EUR',
          date: DateTime(2026, 11, 20),
          createdAt: DateTime(2026, 11, 20),
          splits: [_split('e2', _lea, 450), _split('e2', _sam, 450)],
        ),
      ];

  @override
  Future<List<Settlement>> listSettlements(String groupId) async => [
        Settlement(
          id: 'p1',
          groupId: _home,
          fromUserId: _sam,
          toUserId: _me,
          amount: 500,
          status: SettlementStatus.pending,
          createdBy: _sam,
          createdAt: DateTime(2026, 12, 1),
        ),
      ];

  @override
  Future<Settlement> createGroupSettlement(
      String groupId, CreateSettlementRequest req,
      {String? idempotencyKey}) async {
    settled.add(req);
    return Settlement(
      id: 'p2',
      groupId: groupId,
      fromUserId: req.fromUserId,
      toUserId: req.toUserId,
      amount: req.amount,
      status: SettlementStatus.pending,
      createdBy: _me,
      createdAt: DateTime(2026, 12, 18),
    );
  }

  @override
  Future<Settlement> confirmSettlement(String settlementId,
      {String? idempotencyKey}) async {
    answered.add('confirm $settlementId');
    return (await listSettlements(_home)).single;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

Future<FakeFormerFinance> openFormerMoney(
  WidgetTester tester, {
  GlobalKey? boundary,
  Locale? locale,
  ThemeMode themeMode = ThemeMode.light,
}) async {
  final finance = FakeFormerFinance();
  if (boundary == null) {
    await tester.binding.setSurfaceSize(const Size(400, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }
  await tester.pumpWidget(ProviderScope(
    overrides: [
      financeServiceProviderAsync.overrideWith((ref) async => finance),
      currentUserIdProvider.overrideWith((ref) async => _me),
    ],
    child: RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: locale,
        themeMode: themeMode,
        theme: MitlistTheme.light,
        darkTheme: MitlistTheme.dark,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const FormerHouseholdMoneyScreen(
          groupId: _home,
          householdName: 'Linden Street',
          currency: 'EUR',
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return finance;
}

void main() {
  testWidgets('their balance, their expenses and payments, nothing else',
      (tester) async {
    await openFormerMoney(tester);
    expect(find.text('Linden Street'), findsOneWidget);
    expect(find.textContaining('You no longer live here'), findsOneWidget);
    expect(find.text('You pay Sam Rivera'), findsOneWidget);
    expect(find.text('Internet November'), findsOneWidget);
    expect(find.textContaining('You owe'), findsOneWidget);
    expect(find.text('Lea and Sam’s takeaway'), findsNothing);
    expect(find.text('Sam Rivera paid you'), findsOneWidget);
  });

  testWidgets('Settle up records the payment', (tester) async {
    final finance = await openFormerMoney(tester);
    await tester.tap(find.text('Settle up'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm').last);
    await tester.pumpAndSettle();
    expect(finance.settled.single.fromUserId, _me);
    expect(finance.settled.single.toUserId, _sam);
    expect(finance.settled.single.amount, 1200);
    expect(find.text('All settled up'), findsOneWidget);
  });

  testWidgets('a payment to them is theirs to confirm', (tester) async {
    final finance = await openFormerMoney(tester);
    await tester.ensureVisible(find.text('Confirm'));
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(finance.answered, ['confirm p1']);
  });
}
