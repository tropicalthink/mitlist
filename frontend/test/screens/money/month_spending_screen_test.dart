import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/screens/money/month_spending_screen.dart';
import 'package:mitlist/services/finance_service.dart';
import 'package:mitlist/widgets/icons.dart';

Expense _e(String id, String d, String category, int cents, DateTime date) =>
    Expense(
      id: id,
      groupId: 'g',
      payerId: 'me',
      amount: cents,
      baseAmount: cents,
      fxRate: 1,
      description: d,
      category: category,
      currency: 'EUR',
      notes: '',
      date: date,
      createdAt: date,
    );

void main() {
  Future<void> pump(WidgetTester tester,
      {List<Expense> saved = const [],
      List<Expense> server = const [],
      Map<String, String> synced = const {}}) async {
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        financeRepositoryProvider
            .overrideWith((ref) async => _Repo(saved, synced)),
        financeServiceProviderAsync
            .overrideWith((ref) async => _Service(server)),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MonthSpendingScreen(
          groupId: 'g',
          currency: 'EUR',
          now: DateTime(2026, 12, 11),
        ),
      ),
    ));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('this month by category, a tap shows the expenses',
      (tester) async {
    await pump(tester, saved: [
      _e('1', 'Lidl', 'groceries', 4200, DateTime(2026, 12, 3)),
      _e('2', 'Pizza night', 'dining', 2800, DateTime(2026, 12, 5)),
      _e('3', 'Aldi', 'groceries', 3000, DateTime(2026, 11, 20)),
    ]);

    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('€70.00'), findsOneWidget);
    // The total's; a category says its own once it is open.
    expect(find.text('€30.00 the month before'), findsOneWidget);
    expect(find.text('Groceries'), findsOneWidget);
    expect(find.byIcon(AppIcons.categoryGroceries), findsOneWidget);
    expect(find.text('Lidl'), findsNothing);

    await tester.tap(find.text('Groceries'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Lidl'), findsOneWidget);
    expect(find.text('€30.00 the month before'), findsNWidgets(2));
    expect(find.text('Pizza night'), findsNothing);
  });

  testWidgets(
      'an expense added just before opening counts once when it syncs meanwhile',
      (tester) async {
    // Saved on the phone under its local id; the server's page already has
    // it under the id it was given when the visit's changes went out.
    await pump(tester, saved: [
      _e('local-1', 'Lidl', 'groceries', 4200, DateTime(2026, 12, 3)),
    ], server: [
      _e('srv-1', 'Lidl', 'groceries', 4200, DateTime(2026, 12, 3)),
    ], synced: {
      'local-1': 'srv-1'
    });

    expect(find.text('€42.00'), findsWidgets);
    expect(find.text('€84.00'), findsNothing);
  });

  testWidgets('older months fill in from the server', (tester) async {
    await pump(tester, saved: [
      _e('1', 'Lidl', 'groceries', 4200, DateTime(2026, 12, 3)),
    ], server: [
      _e('1', 'Lidl', 'groceries', 4200, DateTime(2026, 12, 3)),
      _e('9', 'Train', 'transport', 1900, DateTime(2026, 10, 2)),
    ]);

    await tester.tap(find.byTooltip('Previous month'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.text('Nothing spent in November 2026'), findsOneWidget);
    expect(find.text('€19.00 the month before'), findsWidgets);
    // Nothing after this month.
    await tester.tap(find.byTooltip('Next month'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('Next month'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('December 2026'), findsOneWidget);
  });
}

class _Repo implements FinanceRepository {
  _Repo(this.saved, [this.synced = const {}]);
  final List<Expense> saved;
  final Map<String, String> synced;

  @override
  String resolveId(String id) => synced[id] ?? id;

  @override
  Stream<List<Expense>> watchExpensesByGroup(String groupId) =>
      Stream.value(saved);

  @override
  Future<List<Expense>> getExpensesByGroupOnce(String groupId) async => saved;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Service implements FinanceService {
  _Service(this.server);
  final List<Expense> server;

  @override
  Future<List<Expense>> listExpenses(String groupId,
          {int limit = 50, int offset = 0}) async =>
      server.skip(offset).take(limit).toList();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
