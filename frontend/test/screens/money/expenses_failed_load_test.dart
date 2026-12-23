import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show sseServiceProvider;
import 'package:mitlist/screens/money/expenses_screen.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/former_households_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

// plans/051 finding 8: a money screen that could not load says so and
// offers Retry. It never makes up a balance ("All square", $0.00).

const _groupId = '11111111-1111-1111-1111-111111111111';

class _Auth implements AuthService {
  @override
  User? get cachedMe => User(
        id: 'me',
        email: 'me@example.com',
        firstName: 'Mira',
        lastName: 'Kaya',
        isActive: true,
        isVerified: true,
        isGuest: false,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

class _NoSse extends SseService {
  final _c = StreamController<SseEvent>.broadcast();
  @override
  Future<void> connect(String groupId) async {}
  @override
  Stream<SseEvent> get events => _c.stream;
  @override
  void dispose() => _c.close();
}

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
      const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
      MockStreamHandler.inline(onListen: (arguments, events) {}),
    );
    SharedPreferences.setMockInitialValues({'current_group_id': _groupId});
  });

  testWidgets('a failed load shows the error and Retry, no balance', (
    tester,
  ) async {
    late AppLocalizations l10n;
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          authServiceProviderAsync.overrideWith((ref) async => _Auth()),
          cachedGroupsProvider.overrideWith(
            (ref) async => [
              Group(
                id: _groupId,
                name: 'Lindenstrasse 12',
                currency: 'EUR',
                memberCount: 4,
                createdAt: DateTime.utc(2026, 1, 1),
                updatedAt: DateTime.utc(2026, 1, 1),
              ),
            ],
          ),
          financeRepositoryProvider.overrideWith(
            (ref) async => throw Exception('500'),
          ),
          sseServiceProvider.overrideWithValue(_NoSse()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              l10n = AppLocalizations.of(context)!;
              return const ExpensesScreen();
            },
          ),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(find.text(l10n.loadErrorExpenses), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is AppButton && w.text == l10n.commonRetry,
      ),
      findsOneWidget,
    );
    expect(find.text(l10n.expenseAllSquare), findsNothing);
    expect(find.text(l10n.expenseNoOneOwes), findsNothing);
    expect(find.textContaining('0.00'), findsNothing);
    // Nothing to switch between and nothing to add to.
    expect(
      find.byWidgetPredicate(
        (w) => w is AppButton && w.text == l10n.expenseAddExpense,
      ),
      findsNothing,
    );
  });

  testWidgets(
      'someone who moved out with money open is not told they are even, and '
      'finds it here', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late AppLocalizations l10n;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          authServiceProviderAsync.overrideWith((ref) async => _Auth()),
          cachedGroupsProvider.overrideWith((ref) async => const []),
          formerHouseholdsProvider.overrideWith((ref) async => [
                FormerHousehold.fromJson(const {
                  'group_id': _groupId,
                  'name': 'Lindenstrasse 12',
                  'currency': 'EUR',
                }),
              ]),
          sseServiceProvider.overrideWithValue(_NoSse()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              l10n = AppLocalizations.of(context)!;
              return const ExpensesScreen();
            },
          ),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text(l10n.commonNoHousehold), findsOneWidget);
    expect(find.text(l10n.expenseAllSquare), findsNothing);
    expect(find.textContaining('0.00'), findsNothing);
    expect(
        find.text(l10n.formerMoneyTitle('Lindenstrasse 12')), findsOneWidget);
  });
}
