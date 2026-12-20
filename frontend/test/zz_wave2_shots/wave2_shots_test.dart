import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' hide Split;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart'
    show appDatabaseProvider, sseServiceProvider;
import 'package:mitlist/screens/chores/chores_screen.dart';
import 'package:mitlist/screens/money/expenses_screen.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;
import 'package:mitlist/theme/theme.dart';

import '../screens/chores/support/chores_harness.dart';
import '../screens/money/expenses_screen_test.dart' as money
    show
        FakeAuthService,
        FakeFinanceRepository,
        FakeFinanceService,
        FakeGroupService;
import '../support/fakes.dart' as fakes;

/// Plan 072 wave 2: Chores done and Money's balance reaching zero, mid-moment
/// and settled, at 360 wide in en light, en dark and de light. Runs only with
/// `WAVE2_SHOTS=<dir>`.
final _out = Platform.environment['WAVE2_SHOTS'];

Future<void> _loadFonts() async {
  for (final (family, asset) in [
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('Inter', 'assets/fonts/InterVariable.ttf'),
    ('JetBrains Mono', 'assets/fonts/JetBrainsMono.ttf'),
    ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
  ]) {
    try {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    } catch (_) {}
  }
}

CurrentChore _due(String id, String name) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day, 12);
  return CurrentChore(
    chore: Chore(
      id: id,
      groupId: choresGroupId,
      name: name,
      rotationType: 'sequential',
      frequency: 'weekly',
      isActive: true,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    ),
    pendingAssignment: ChoreAssignment(
      id: 'a-$id',
      choreId: id,
      userId: aylinId,
      status: 'pending',
      dueDate: today,
      assignedAt: today.subtract(const Duration(days: 7)),
      completedAt: null,
    ),
    dueStatus: 'due_today',
    assignedToMe: false,
    nextAssigneeUserId: theoId,
  );
}

const _me = '22222222-2222-2222-2222-222222222222';
const _jonas = '44444444-4444-4444-4444-444444444444';

FinanceSummary _owing(int cents) => FinanceSummary(
      balances: [
        BalanceEntry(
            userId: _me,
            displayName: 'Mira Klein',
            paid: 0,
            owed: cents,
            total: -cents),
        BalanceEntry(
            userId: _jonas,
            displayName: 'Jonas Becker',
            paid: cents,
            owed: 0,
            total: cents),
      ],
      reimbursements: [
        if (cents > 0)
          ReimbursementSuggestion(
            fromUserId: _me,
            fromDisplayName: 'Mira Klein',
            toUserId: _jonas,
            toDisplayName: 'Jonas Becker',
            amount: cents,
          ),
      ],
    );

class _Repo extends money.FakeFinanceRepository {
  _Repo(super.service, this.current) : super(summary: current);
  FinanceSummary current;
  final _summaries = StreamController<FinanceSummary?>.broadcast();
  void set(FinanceSummary next) {
    current = next;
    _summaries.add(next);
  }

  @override
  Stream<FinanceSummary?> watchSummaryByGroup(String groupId) async* {
    yield current;
    yield* _summaries.stream;
  }

  @override
  Future<FinanceSummary?> getSummaryOnce(String groupId) async => current;

  @override
  Future<int> serverExpenseCount(String groupId) async => 0;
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

void main() {
  final key = GlobalKey();
  late AppLocalizations l10n;

  Future<void> shoot(WidgetTester tester, String name) async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory(_out!).createSync(recursive: true);
      File('$_out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(360 * 2, 800 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
      MockStreamHandler.inline(onListen: (arguments, events) {}),
    );
  }

  Widget app(Widget home, Locale locale, ThemeMode mode) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: MitlistTheme.light,
        darkTheme: MitlistTheme.dark,
        themeMode: mode,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: RepaintBoundary(
          key: key,
          child: Builder(builder: (context) {
            l10n = AppLocalizations.of(context)!;
            return home;
          }),
        ),
      );

  Future<void> frames(WidgetTester tester, int n, [int ms = 100]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(Duration(milliseconds: ms));
    }
  }

  for (final (lang, dark) in const [
    ('en', false),
    ('en', true),
    ('de', false)
  ]) {
    final mode = dark ? ThemeMode.dark : ThemeMode.light;
    final tag = '$lang-${dark ? 'dark' : 'light'}';

    testWidgets('chores done $tag', (tester) async {
      await _loadFonts();
      phone(tester);
      SharedPreferences.setMockInitialValues({
        'current_group_id': choresGroupId,
        'chores_filter_me': false,
      });
      final name = lang == 'de' ? 'Badezimmer putzen' : 'Clean the bathroom';
      final repo = FakeChoreRepo([
        _due('c1', name),
        _due('c2', lang == 'de' ? 'Müll rausbringen' : 'Take out the bins'),
      ]);
      final db = AppDatabase(drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ));
      addTearDown(db.close);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_Sse()),
          authStateProvider.overrideWith((ref) => true),
          currentUserIdProvider.overrideWith((ref) async => null),
          cachedGroupsProvider.overrideWith((ref) async => [choresGroup]),
          choreRepositoryProvider.overrideWith((ref) async => repo),
          groupRepositoryProvider
              .overrideWith((ref) async => FakeGroupRepo(choresGroup)),
          choreServiceProviderAsync
              .overrideWith((ref) async => OfflineChoreService()),
          groupServiceProviderAsync
              .overrideWith((ref) async => FakeGroupService()),
        ],
        child: app(const ChoresScreen(), Locale(lang), mode),
      ));
      await frames(tester, 10);
      await tester.tap(find.bySemanticsLabel(l10n.choreMarkDone(name)));
      await frames(tester, 9);
      await shoot(tester, 'chores-done-mid-$tag');
      await frames(tester, 30);
      await tester.pump(const Duration(seconds: 2));
      await frames(tester, 10);
      await shoot(tester, 'chores-done-settled-$tag');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    }, skip: _out == null);

    testWidgets('balance to zero $tag', (tester) async {
      await _loadFonts();
      phone(tester);
      SharedPreferences.setMockInitialValues({'current_group_id': groupIdM});
      final db = AppDatabase(drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ));
      addTearDown(db.close);
      final group = Group(
        id: groupIdM,
        name: 'Lindenstrasse 12',
        currency: 'EUR',
        memberCount: 2,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );
      final user = User(
        id: _me,
        email: 'mira@example.com',
        firstName: 'Mira',
        lastName: 'Klein',
        isActive: true,
        isVerified: true,
        isGuest: false,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );
      final day = DateTime.now().toUtc();
      final service = money.FakeFinanceService(expenses: [
        for (final (i, what, cents) in [
          (0, lang == 'de' ? 'Wocheneinkauf' : 'Weekly shop', 4218),
          (1, lang == 'de' ? 'Internet' : 'Internet', 3999),
        ])
          Expense(
            id: 'e$i',
            groupId: groupIdM,
            payerId: i == 0 ? _jonas : _me,
            amount: cents,
            baseAmount: cents,
            fxRate: 1,
            description: what,
            category: 'groceries',
            currency: 'EUR',
            notes: '',
            date: day,
            createdAt: day,
          ),
      ]);
      final repo = _Repo(service, _owing(1609));
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync
              .overrideWith((ref) async => money.FakeGroupService(
                  groups: [group],
                  groupDetail: group,
                  members: const [
                    GroupMemberProfile(
                        userId: _me, displayName: 'Mira Klein', role: 'member'),
                    GroupMemberProfile(
                        userId: _jonas,
                        displayName: 'Jonas Becker',
                        role: 'member'),
                  ])),
          authServiceProviderAsync.overrideWith(
              (ref) async => money.FakeAuthService(currentUser: user)),
          financeServiceProviderAsync.overrideWith((ref) async => service),
          financeRepositoryProvider.overrideWith((ref) async => repo),
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(_Sse()),
        ],
        child: app(const ExpensesScreen(), Locale(lang), mode),
      ));
      await frames(tester, 12);
      await shoot(tester, 'balance-before-$tag');
      repo.set(_owing(0));
      await tester.pump();
      await frames(tester, 3);
      await shoot(tester, 'balance-zero-mid-$tag');
      await frames(tester, 25);
      await shoot(tester, 'balance-zero-settled-$tag');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    }, skip: _out == null);
  }
}

const groupIdM = '11111111-1111-1111-1111-111111111111';
