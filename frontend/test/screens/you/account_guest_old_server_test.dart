import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/guest_account_harness.dart';

/// A v1.0.5 server answers a guest upgrade without a claim, mails a code and
/// keeps the account a guest until it is entered. The app must ask for that
/// code, not announce an account that does not exist yet.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'on a v1.0.5 server the upgrade asks for the emailed code, not '
      '"Account created"', (tester) async {
    await pumpGuestAccount(tester, GuestAuth(claim: null, keepsGuest: true));
    await upgradeWithEmail(tester, 'sam@example.com');

    expect(find.text('Account created. Welcome!'), findsNothing);
    expect(find.text('Verify your email'), findsOneWidget);
    Navigator.of(tester.element(find.text('Verify your email'))).pop();
    await settle(tester);

    // Later, in a new session of the app: still a guest, still waiting.
    await tester.pumpWidget(const SizedBox());
    final later = GuestAuth(claim: null, keepsGuest: true)
      ..me = guestUser(email: 'sam@example.com');
    await pumpGuestAccount(tester, later);
    expect(find.text('Finish setting up your account'), findsOneWidget);
    await tapText(tester, 'Enter code');
    await tapText(tester, 'Send a new code');
    expect(later.resentEmail, 'sam@example.com');
    expect(later.resentClaim, isNull);
    await tester.pump(const Duration(seconds: 10));
  });
}
