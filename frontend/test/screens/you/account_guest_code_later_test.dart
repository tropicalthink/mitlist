import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/guest_account_harness.dart';

/// A guest who starts the email upgrade and closes the code sheet is told
/// they can enter the code any time from their account page. That has to be
/// true: the page offers the code again, for that address and that claim,
/// also after the app was closed.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a guest can enter the upgrade code later from the account page',
      (tester) async {
    await pumpGuestAccount(tester, GuestAuth());
    await upgradeWithEmail(tester, 'sam@example.com');

    // The code sheet opens; the guest leaves it for later.
    expect(find.text('Verify your email'), findsOneWidget);
    Navigator.of(tester.element(find.text('Verify your email'))).pop();
    await settle(tester);
    expect(find.text('You can enter the code any time from your account page.'),
        findsOneWidget);

    // Later, in a new session of the app.
    await tester.pumpWidget(const SizedBox());
    final later = GuestAuth();
    await pumpGuestAccount(tester, later);
    expect(find.text('Finish setting up your account'), findsOneWidget);
    expect(find.textContaining('sam@example.com'), findsOneWidget);

    await tapText(tester, 'Enter code');
    expect(find.text('Verify your email'), findsOneWidget);
    await tapText(tester, 'Send a new code');
    expect(later.resentEmail, 'sam@example.com');
    expect(later.resentClaim, 'claim-1');
    await tester.pump(const Duration(seconds: 10));
  });
}
