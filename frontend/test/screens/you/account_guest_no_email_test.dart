import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/guest_account_harness.dart';

/// A server with no email provider cannot send a code, so it upgrades the
/// guest at once and answers without a claim: the guest is then a full
/// account, with no code to wait for.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'on a server without email the upgrade finishes without asking for a '
      'code', (tester) async {
    await pumpGuestAccount(tester, GuestAuth(claim: null));
    await upgradeWithEmail(tester, 'sam@example.com');

    expect(find.text('Verify your email'), findsNothing);
    expect(find.text('Account created. Welcome!'), findsOneWidget);
    expect(find.text("You're on a guest account"), findsNothing);
    expect(find.text('Finish setting up your account'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });
}
