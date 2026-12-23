import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/screens/you/account_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/guest_account_harness.dart';

void main() {
  testWidgets('a household left from its settings goes from the page behind',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    var households = [
      Group(
        id: '11111111-1111-1111-1111-111111111111',
        name: 'Flat 4B',
        memberCount: 4,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    ];
    await pumpGuestAccount(tester, GuestAuth(), households: () => households);
    expect(find.text('Flat 4B'), findsOneWidget);

    households = [];
    ProviderScope.containerOf(tester.element(find.byType(AccountScreen)))
        .invalidate(cachedGroupsProvider);
    await settle(tester);
    expect(find.text('Flat 4B'), findsNothing);
  });
}
