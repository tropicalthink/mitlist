import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/guest_account_harness.dart';

/// The server refuses a guest upgrade to an address that already has an
/// account with 409 "email is not available". The form says the address is
/// taken, in the person's language, not that someone else changed something.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a taken address says so in German', (tester) async {
    const locale = Locale('de');
    final de = lookupAppLocalizations(locale);
    final request = RequestOptions(path: '/auth/guest/convert');
    final taken = apiException(DioException(
      requestOptions: request,
      type: DioExceptionType.badResponse,
      response: Response(
        requestOptions: request,
        statusCode: 409,
        data: {'error': 'conflict', 'message': 'email is not available'},
      ),
    ));
    await pumpGuestAccount(tester, GuestAuth(convertError: taken),
        locale: locale);
    await upgradeWithEmail(tester, 'taken@example.com', locale: locale);

    expect(find.text(de.authSignupEmailTaken), findsOneWidget);
    expect(find.text(de.errorConflict), findsNothing);
  });
}
