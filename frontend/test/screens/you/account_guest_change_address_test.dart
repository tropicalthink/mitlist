import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/services/pending_guest_conversion.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/guest_account_harness.dart';

/// A guest who gave an address whose code never comes (a typo, or someone
/// else proved the address first) is not stuck on "Enter code": they can
/// start over with another address, or link Google instead.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({
        '${PendingGuestConversion.keyPrefix}$guestId':
            jsonEncode({'email': 'sam@exmaple.com', 'claim': 'dead-claim'}),
      }));

  testWidgets('a guest waiting on a code can use a different address or Google',
      (tester) async {
    final en = lookupAppLocalizations(const Locale('en'));
    final auth = GuestAuth(claim: 'claim-2');
    await pumpGuestAccount(tester, auth, google: true);
    expect(find.text('Finish setting up your account'), findsOneWidget);
    // Google waits behind the guest's one line, beside the code card.
    await tapText(tester, en.accountGuestSaveRow);
    expect(find.text(en.authLoginGoogle), findsOneWidget);
    Navigator.of(tester.element(find.text(en.authLoginGoogle))).pop();
    await settle(tester);

    await tapText(tester, 'Use a different address');
    await fillUpgradeSheet(tester, 'sam@example.com');
    expect(find.text('Verify your email'), findsOneWidget);
    await tapText(tester, 'Send a new code');
    expect(auth.resentEmail, 'sam@example.com');
    expect(auth.resentClaim, 'claim-2');

    Navigator.of(tester.element(find.text('Verify your email'))).pop();
    await settle(tester);
    expect(find.textContaining('sam@example.com'), findsOneWidget);
    expect(find.textContaining('sam@exmaple.com'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });
}
