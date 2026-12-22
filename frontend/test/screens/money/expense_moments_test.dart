import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' hide Split;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/moments/pieces/ink_arrival.dart';
import 'package:mitlist/moments/pieces/ink_flow.dart';
import 'package:mitlist/moments/pieces/rolling_figure.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart'
    show appDatabaseProvider, sseServiceProvider;
import 'package:mitlist/router.dart' show currentGroupIdProvider;
import 'package:mitlist/screens/money/expenses_screen.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/utils/thread_ledger.dart';

import '../../support/fakes.dart' as fakes;
import 'expenses_screen_test.dart'
    show
        FakeAuthService,
        FakeFinanceRepository,
        FakeFinanceService,
        FakeGroupService;

/// Plan 072, Money: the balance rolls to its new figure; reaching zero, the
/// two inks meet under it and the card says who you are even with; a payment
/// to you arrives in the payer's ink with their name. Light, dark and
/// reduced motion.

const groupId = '11111111-1111-1111-1111-111111111111';
const otherGroupId = '55555555-5555-5555-5555-555555555555';
const me = '22222222-2222-2222-2222-222222222222';
const jonas = '44444444-4444-4444-4444-444444444444';

FinanceSummary owing(int cents) => FinanceSummary(
      balances: [
        BalanceEntry(
            userId: me,
            displayName: 'Test User',
            paid: 0,
            owed: cents,
            total: -cents),
        BalanceEntry(
            userId: jonas,
            displayName: 'Jonas Becker',
            paid: cents,
            owed: 0,
            total: cents),
      ],
      reimbursements: [
        if (cents > 0)
          ReimbursementSuggestion(
            fromUserId: me,
            fromDisplayName: 'Test User',
            toUserId: jonas,
            toDisplayName: 'Jonas Becker',
            amount: cents,
          ),
      ],
    );

/// A shop Jonas paid, half of it the reader's.
Expense shop() => Expense(
      id: 'e-shop',
      groupId: groupId,
      payerId: jonas,
      amount: 2000,
      baseAmount: 2000,
      description: 'Groceries',
      category: 'groceries',
      currency: 'EUR',
      date: DateTime.now(),
      createdAt: DateTime.now(),
      splits: [
        Split(
            id: 's1',
            expenseId: 'e-shop',
            userId: me,
            amount: 1000,
            isSettled: false,
            createdAt: DateTime.now()),
        Split(
            id: 's2',
            expenseId: 'e-shop',
            userId: jonas,
            amount: 1000,
            isSettled: false,
            createdAt: DateTime.now()),
      ],
    );

/// The cache as the screen hears it: summaries and payments arrive later.
class LiveFinanceRepo extends FakeFinanceRepository {
  LiveFinanceRepo(super.service, this.current) : super(summary: current);

  /// Null while the balance has not been read yet.
  FinanceSummary? current;

  /// Expenses still queued on the device.
  final pending = <String>{};
  final _summaries = StreamController<FinanceSummary?>.broadcast();
  final _payments = StreamController<List<Settlement>>.broadcast();

  void setSummary(FinanceSummary next) {
    current = next;
    _summaries.add(next);
  }

  void setPayments(List<Settlement> next) {
    settlements
      ..clear()
      ..addAll(next);
    _payments.add(List.of(next));
  }

  @override
  Stream<FinanceSummary?> watchSummaryByGroup(String groupId) async* {
    yield current;
    yield* _summaries.stream;
  }

  @override
  Future<FinanceSummary?> getSummaryOnce(String groupId) async => current;

  @override
  Stream<List<Settlement>> watchSettlements(String groupId) async* {
    yield List.of(settlements);
    yield* _payments.stream;
  }

  @override
  Future<List<Settlement>> loadSettlements(String groupId) async => settlements;

  @override
  Future<int> serverExpenseCount(String groupId) async => 0;

  @override
  String resolveId(String id) => id;

  @override
  Future<bool> isPendingExpense(String expenseId) async =>
      pending.contains(expenseId);
}

class _Sse extends SseService {
  _Sse() : super(fakes.FakeTokenStore());
  final _events = StreamController<SseEvent>.broadcast();
  @override
  Stream<SseEvent> get events => _events.stream;
  @override
  Future<void> connect(String groupId) async {}
  @override
  void dispose() => _events.close();
}

class Money {
  late LiveFinanceRepo repo;
  late AppLocalizations l10n;
  final haptics = <String>[];

  Future<void> pump(
    WidgetTester tester, {
    required FinanceSummary? summary,
    Set<String> pending = const {},
    ThemeMode mode = ThemeMode.light,
    bool reduceMotion = false,
    Locale? locale,
    Size size = const Size(390, 844),
    List<Expense> expenses = const [],
    Map<String, Object> prefs = const {},
    int settleFrames = 10,
    Widget Function(Widget child)? wrap,
  }) async {
    SharedPreferences.setMockInitialValues(
        {'current_group_id': groupId, ...prefs});
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        haptics.add('${call.arguments}');
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    // The native patterns: none here, so the plain haptics stand in.
    const native = MethodChannel('me.mitlist/haptics');
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(native, (call) async => false);
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(native, null));
    tester.binding.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
      MockStreamHandler.inline(onListen: (arguments, events) {}),
    );
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    final group = Group(
      id: groupId,
      name: 'Test Household',
      currency: 'EUR',
      memberCount: 2,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    final other = Group(
      id: otherGroupId,
      name: 'Other Household',
      currency: 'EUR',
      memberCount: 2,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    final user = User(
      id: me,
      email: 'user@example.com',
      firstName: 'Test',
      lastName: 'User',
      isActive: true,
      isVerified: true,
      isGuest: false,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    final service = FakeFinanceService(expenses: List.of(expenses));
    repo = LiveFinanceRepo(service, summary)..pending.addAll(pending);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authStateProvider.overrideWith((ref) => true),
        groupServiceProviderAsync.overrideWith((ref) async => FakeGroupService(
              groups: [group, other],
              groupDetail: group,
              members: const [
                GroupMemberProfile(
                    userId: me, displayName: 'Test User', role: 'member'),
                GroupMemberProfile(
                    userId: jonas, displayName: 'Jonas Becker', role: 'member'),
              ],
            )),
        authServiceProviderAsync
            .overrideWith((ref) async => FakeAuthService(currentUser: user)),
        financeServiceProviderAsync.overrideWith((ref) async => service),
        financeRepositoryProvider.overrideWith((ref) async => repo),
        appDatabaseProvider.overrideWithValue(db),
        sseServiceProvider.overrideWithValue(_Sse()),
      ],
      child: MaterialApp(
        theme: MitlistTheme.light,
        darkTheme: MitlistTheme.dark,
        themeMode: mode,
        locale: locale,
        debugShowCheckedModeBanner: false,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (context) {
          l10n = AppLocalizations.of(context)!;
          final screen = MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: reduceMotion),
            child: const ExpensesScreen(),
          );
          return wrap?.call(screen) ?? screen;
        }),
      ),
    ));
    await frames(tester, settleFrames);
  }

  Future<void> frames(WidgetTester tester, int n) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}

void main() {
  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    final tag = mode == ThemeMode.dark ? 'dark' : 'light';

    testWidgets('settling up rolls to zero and the inks meet ($tag)',
        (tester) async {
      final money = Money();
      await money.pump(tester, summary: owing(2000), mode: mode);
      expect(find.text('€20.00'), findsWidgets);
      expect(find.byType(InkFlow), findsNothing,
          reason: 'never on the first read');

      money.haptics.clear();
      money.repo.setSummary(owing(0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      // Rolling: the odometer paints over the still copy.
      expect(
          find.descendant(
              of: find.byType(RollingFigure),
              matching: find.byType(CustomPaint)),
          findsWidgets);

      await money.frames(tester, 20);
      expect(find.text('€0.00'), findsWidgets);
      expect(find.byType(InkFlow), findsOneWidget);
      expect(find.text('You and Jonas are even.'), findsOneWidget);
      expect(money.haptics, isEmpty,
          reason: 'Jonas confirmed it on their phone (D-84)');

      await money.frames(tester, 20);
      expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('with reduced motion the zero shows at once, words and all',
      (tester) async {
    final money = Money();
    await money.pump(tester, summary: owing(2000), reduceMotion: true);
    money.repo.setSummary(owing(0));
    await tester.pump();
    await tester.pump();
    expect(
        find.descendant(
            of: find.byType(RollingFigure), matching: find.byType(CustomPaint)),
        findsNothing);
    expect(find.text('€0.00'), findsWidgets);
    await tester.pump();
    expect(find.text('You and Jonas are even.'), findsOneWidget);
    await money.frames(tester, 10);
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
  });

  group('thread 4: even while Money was closed', () {
    testWidgets('the inks meet the next time Money opens, once',
        (tester) async {
      final money = Money();
      await money.pump(tester,
          summary: owing(0),
          prefs: {BalanceSeen.prefKey(me, groupId): '-2000|$jonas'});
      await money.frames(tester, 10);
      expect(find.byType(InkFlow), findsOneWidget);
      expect(find.text('You and Jonas are even.'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(BalanceSeen.read(prefs, me, groupId)?.cents, 0,
          reason: 'the next visit is not told again');
      await money.frames(tester, 20);
      expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
    });

    testWidgets('a balance not read yet is not an even one', (tester) async {
      final money = Money();
      await money.pump(tester,
          summary: null,
          expenses: [shop()],
          prefs: {BalanceSeen.prefKey(me, groupId): '-2000|$jonas'});
      await money.frames(tester, 10);
      expect(find.text('You and Jonas are even.'), findsNothing);
      expect(find.text(money.l10n.expenseAllSquare), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(BalanceSeen.read(prefs, me, groupId)?.cents, -2000,
          reason: 'what was seen is still what was seen');

      // Read at last, still owed: nothing closed.
      money.repo.setSummary(owing(2000));
      await money.frames(tester, 20);
      expect(find.text('€20.00'), findsWidgets);
      expect(find.byType(InkFlow), findsNothing);
      expect(find.text('You and Jonas are even.'), findsNothing);
    });

    testWidgets('even when it was last seen: nothing', (tester) async {
      final money = Money();
      await money.pump(tester,
          summary: owing(0), prefs: {BalanceSeen.prefKey(me, groupId): '0|'});
      await money.frames(tester, 10);
      expect(find.byType(InkFlow), findsNothing);
    });

    testWidgets('owing now: remembered for the next visit', (tester) async {
      final money = Money();
      await money.pump(tester, summary: owing(2000));
      await money.frames(tester, 5);
      final prefs = await SharedPreferences.getInstance();
      final seen = BalanceSeen.read(prefs, me, groupId);
      expect(seen?.cents, -2000);
      expect(seen?.withIds, {jonas});
    });
  });

  group('threads (plan 072)', () {
    Map<String, Object> note(DateTime at) => {
          ShopThreadNote.prefKey(me, groupId): jsonEncode({
            'expense_id': 'e-shop',
            'list': 'Groceries',
            'at': at.toUtc().toIso8601String(),
          }),
        };

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      final tag = mode == ThemeMode.dark ? 'dark' : 'light';
      testWidgets(
          'a shop split since the last visit rolls the balance from '
          'before it and names the shop, once ($tag)', (tester) async {
        final at = DateTime.now().subtract(const Duration(hours: 2));
        final money = Money();
        money.haptics.clear();
        await money.pump(tester,
            summary: owing(1000),
            mode: mode,
            expenses: [shop()],
            prefs: note(at));
        final words = money.l10n
            .momentShopInBalance('Groceries', DateFormat.EEEE('en').format(at));
        expect(find.text(words), findsOneWidget);
        expect(
            find.byKey(const ValueKey('balance-thread-note')), findsOneWidget);
        await money.frames(tester, 30);
        expect(find.text('€10.00'), findsWidgets);
        expect(money.haptics, isEmpty, reason: 'nobody\'s hand moved it here');
        expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(ShopThreadNote.prefKey(me, groupId)), isNull,
            reason: 'told once');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('reduced motion: no roll, the words still say it',
        (tester) async {
      final at = DateTime.now().subtract(const Duration(hours: 2));
      final money = Money();
      await money.pump(tester,
          summary: owing(1000),
          reduceMotion: true,
          expenses: [shop()],
          prefs: note(at));
      expect(
          find.descendant(
              of: find.byType(RollingFigure),
              matching: find.byType(CustomPaint)),
          findsNothing);
      expect(
          find.text(money.l10n.momentShopInBalance(
              'Groceries', DateFormat.EEEE('en').format(at))),
          findsOneWidget);
    });

    testWidgets('a shop the balance does not count yet waits', (tester) async {
      final money = Money();
      await money.pump(tester,
          summary: owing(0),
          expenses: [shop()],
          pending: {'e-shop'},
          prefs: note(DateTime.now().subtract(const Duration(hours: 2))));
      await money.frames(tester, 10);
      expect(find.byKey(const ValueKey('balance-thread-note')), findsNothing,
          reason: 'the balance has not moved by it');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(ShopThreadNote.prefKey(me, groupId)), isNotNull);

      // It synced and the balance counts it: now it is told.
      money.repo.pending.clear();
      money.repo.setSummary(owing(1000));
      await money.frames(tester, 20);
      expect(find.byKey(const ValueKey('balance-thread-note')), findsOneWidget);
      expect(find.text('€10.00'), findsWidgets);
    });

    testWidgets("another household's balance does not carry this one's shop",
        (tester) async {
      final money = Money();
      await money.pump(tester,
          summary: owing(1000),
          expenses: [shop()],
          prefs: note(DateTime.now().subtract(const Duration(hours: 2))));
      expect(find.byKey(const ValueKey('balance-thread-note')), findsOneWidget);
      await ProviderScope.containerOf(
              tester.element(find.byType(ExpensesScreen)))
          .read(currentGroupIdProvider.notifier)
          .set(otherGroupId);
      await money.frames(tester, 20);
      expect(find.byKey(const ValueKey('balance-thread-note')), findsNothing);
    });

    testWidgets('a week-old shop is history: nothing said', (tester) async {
      final money = Money();
      await money.pump(tester,
          summary: owing(1000),
          expenses: [shop()],
          prefs: note(DateTime.now().subtract(const Duration(days: 8))));
      expect(find.byKey(const ValueKey('balance-thread-note')), findsNothing);
    });
  });

  testWidgets('a payment to you arrives with the payer\'s name, no buzz',
      (tester) async {
    final money = Money();
    await money.pump(tester, summary: owing(0));
    await tester.tap(find.text(money.l10n.expenseTabSettlements).first);
    await money.frames(tester, 6);
    money.haptics.clear();

    money.repo.setPayments([
      Settlement(
        id: 's1',
        groupId: groupId,
        fromUserId: jonas,
        toUserId: me,
        amount: 2000,
        status: SettlementStatus.pending,
        createdBy: jonas,
        createdAt: DateTime.now(),
      ),
    ]);
    await money.frames(tester, 4);

    expect(find.byType(InkArrival), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(InkArrival), matching: find.text('Jonas')),
        findsOneWidget);
    expect(money.haptics, isEmpty, reason: 'not the reader\'s hand');
    await money.frames(tester, 40);
    expect(tester.takeException(), isNull);
  });
}
