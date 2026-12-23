// The first launch after signing in on a new phone or browser: nothing is
// saved, not even which household is open. The launch refresh asked for that
// before Home had chosen one, found none and pulled nothing, so Home showed a
// household in use as an empty one until each tab had been opened.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/providers/initial_sync_provider.dart';
import 'package:mitlist/screens/home/household_hub_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_network.dart';
import '../support/offline_app.dart';

void main() {
  setUp(() {
    OfflineApp.setUpPlatform();
    SharedPreferences.setMockInitialValues({});
  });

  OfflineApp householdWithOnlyAList() {
    final app = OfflineApp();
    app.net.routes['GET /chores/current'] = (_) => const FakeReply.ok([]);
    app.net.routes['GET /expenses'] = (_) => const FakeReply.ok([]);
    app.net.link = const Healthy(latency: Duration(milliseconds: 150));
    return app;
  }

  testWidgets('Home shows what the household has, never an empty household',
      (tester) async {
    final app = householdWithOnlyAList();
    await app.open(tester, const HouseholdHubScreen());
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('What do you need?'), findsNothing,
          reason: 'after ${(i + 1) * 50} ms');
    }
    expect(find.text('1 item left'), findsOneWidget);
    expect(
        app.net.requests.where((r) => r.path.endsWith('/items')), hasLength(1));
    await app.dispose(tester);
  });

  testWidgets('Home does not say all is done while the balance is on its way',
      (tester) async {
    final app = householdWithOnlyAList();
    app.net.routes['GET /finance/summary'] = (_) async {
      await Future<void>.delayed(const Duration(seconds: 1));
      return const FakeReply.ok({'balances': [], 'reimbursements': []});
    };
    await app.open(tester, const HouseholdHubScreen());
    for (var ms = 50; ms <= 1000; ms += 50) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('All caught up'), findsNothing, reason: 'after $ms ms');
    }
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('All caught up'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('the launch refresh finds the household by itself',
      (tester) async {
    final app = householdWithOnlyAList();
    // No Home behind it that would choose one.
    await app.open(tester, const SizedBox.shrink());
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(app.container!.read(initialSyncProvider), InitialSyncStatus.done);
    expect(app.net.requests.map((r) => r.path), contains('GET /lists'));
    await app.dispose(tester);
  });
}
