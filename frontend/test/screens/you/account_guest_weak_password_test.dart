import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/guest_account_harness.dart';

/// A guest upgrade with a 9-letter password, or an address that is none,
/// went to the server, which refused it, and the form said only "Something
/// went wrong" in German. The form checks both first and says what is wrong.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  const locale = Locale('de');
  final de = lookupAppLocalizations(locale);

  testWidgets('a password under 10 characters says so in German',
      (tester) async {
    final auth = GuestAuth();
    await pumpGuestAccount(tester, auth, locale: locale);
    await upgradeWithEmail(tester, 'sam@example.com',
        locale: locale, password: 'Otter1234');

    expect(auth.converts, 0);
    expect(find.text(de.authSignupPasswordMinLength), findsOneWidget);
    expect(find.text(de.errorGenericRetry), findsNothing);
  });

  // bcrypt reads 72 bytes: the server refuses more, and the form said only
  // "Something went wrong". 40 umlauts are 40 characters but 80 bytes.
  testWidgets('a password over 72 bytes says so in German', (tester) async {
    final auth = GuestAuth();
    await pumpGuestAccount(tester, auth, locale: locale);
    await upgradeWithEmail(tester, 'sam@example.com',
        locale: locale, password: 'ö' * 40);

    expect(auth.converts, 0);
    expect(
        find.text(
            'Das Passwort ist zu lang. Nutze höchstens 72 Zeichen, mit Umlauten oder Emojis weniger.'),
        findsOneWidget);
    expect(find.text(de.errorGenericRetry), findsNothing);
  });

  testWidgets('an address that is none says so in German', (tester) async {
    final auth = GuestAuth();
    await pumpGuestAccount(tester, auth, locale: locale);
    await upgradeWithEmail(tester, 'sam.example.com', locale: locale);

    expect(auth.converts, 0);
    expect(find.text(de.authEmailInvalid), findsOneWidget);
    expect(find.text(de.errorGenericRetry), findsNothing);
  });
}
