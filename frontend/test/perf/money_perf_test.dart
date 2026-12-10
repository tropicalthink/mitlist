// Runtime perf harness (plans/050, 055 last pass): what the Money timeline
// costs in widget rebuilds per interaction. Prints its numbers.

import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart'
    show appDatabaseProvider, sseServiceProvider;
import 'package:mitlist/screens/money/expenses_screen.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;

import '../screens/money/expenses_screen_test.dart'
    show
        FakeAuthService,
        FakeFinanceRepository,
        FakeFinanceService,
        FakeGroupService;
import '../support/fakes.dart' as fakes;
import 'perf_probe.dart';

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

Future<void> _frames(WidgetTester tester, {int n = 60}) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  const groupId = '11111111-1111-1111-1111-111111111111';
  const userId = '22222222-2222-2222-2222-222222222222';

  testWidgets('money timeline: rebuilds per interaction', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
      const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
      MockStreamHandler.inline(onListen: (arguments, events) {}),
    );
    SharedPreferences.setMockInitialValues({'current_group_id': groupId});
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    final group = Group(
      id: groupId,
      name: 'Home',
      description: '',
      memberCount: 2,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    final user = User(
      id: userId,
      email: 'u@example.com',
      firstName: 'Test',
      lastName: 'User',
      isActive: true,
      isVerified: true,
      isGuest: false,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    final expenses = [
      for (var i = 0; i < 60; i++)
        Expense(
          id: 'expense-$i',
          groupId: groupId,
          payerId: userId,
          amount: 1000 + i * 37,
          baseAmount: 1000 + i * 37,
          fxRate: 1.0,
          description: 'Expense $i',
          category: 'dining',
          currency: 'EUR',
          notes: '',
          date: DateTime.utc(2026, 3, 28 - i ~/ 2),
          createdAt: DateTime.utc(2026, 3, 28 - i ~/ 2),
        ),
    ];
    final financeService = FakeFinanceService(expenses: expenses);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authStateProvider.overrideWith((ref) => true),
        groupServiceProviderAsync.overrideWith((ref) async =>
            FakeGroupService(groups: [group], groupDetail: group)),
        authServiceProviderAsync
            .overrideWith((ref) async => FakeAuthService(currentUser: user)),
        financeServiceProviderAsync.overrideWith((ref) async => financeService),
        financeRepositoryProvider
            .overrideWith((ref) async => FakeFinanceRepository(financeService)),
        appDatabaseProvider.overrideWithValue(db),
        sseServiceProvider.overrideWithValue(_Sse()),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const ExpensesScreen(),
      ),
    ));
    await _frames(tester, n: 90);
    expect(find.text('Expense 0'), findsOneWidget);

    final builds = BuildCounter();
    Future<void> measure(String name, Future<void> Function() act) async {
      builds.start();
      await act();
      await _frames(tester);
      builds.stop();
      // ignore: avoid_print
      print('PERF money $name: rows=${builds.of('_ExpenseRow')} '
          'builds=${builds.total}\n  top: ${builds.top()}');
    }

    await measure('idle 1s', () async {});
    await measure('unrelated outbox write', () async {
      await db.into(db.outboxOps).insert(OutboxOpsCompanion.insert(
          id: 'x1',
          type: 'createListItem',
          payloadJson: '{}',
          createdAt: DateTime.utc(2026)));
    });
    // A queued write elsewhere changes nothing on these rows.
    expect(builds.of('_ExpenseRow'), 0);
    await measure('scroll one screen', () async {
      await tester.drag(find.text('Expense 3'), const Offset(0, -700));
    });
    final watch = Stopwatch();
    var calls = 0;
    // Formatting cost per visible frame: rebuild every row 20 times.
    final el = tester.element(find.byType(ExpensesScreen));
    watch.start();
    for (var i = 0; i < 20; i++) {
      (el as StatefulElement).markNeedsBuild();
      void visit(Element e) {
        if (e.widget.runtimeType.toString() == '_ExpenseRow') {
          e.markNeedsBuild();
          calls++;
        }
        e.visitChildren(visit);
      }

      el.visitChildren(visit);
      await tester.pump();
    }
    watch.stop();
    // ignore: avoid_print
    print(
        'PERF money 20 full rebuilds: ${watch.elapsedMicroseconds ~/ 20} us/frame, rows/frame=${calls ~/ 20}');
  });
}
