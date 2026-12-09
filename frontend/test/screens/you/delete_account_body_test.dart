import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/billing_models.dart';
import 'package:mitlist/screens/you/delete_account_body.dart';

BillingSubscription _sub(String provider, {bool ending = false}) =>
    BillingSubscription(
      id: 's1',
      userId: 'u1',
      provider: provider,
      status: 'active',
      cancelAtPeriodEnd: ending,
    );

Future<void> _pump(WidgetTester tester, BillingSubscription? sub) =>
    tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: DeleteAccountBody(subscription: sub)),
    ));

void main() {
  // The server cannot cancel a store subscription, so before confirming the
  // person is told to cancel it in the store, or it keeps charging them.
  testWidgets('an App Store subscriber is told to cancel in the App Store',
      (tester) async {
    await _pump(tester, _sub('apple'));
    expect(find.textContaining('cancel it in the App Store first'),
        findsOneWidget);
  });

  testWidgets('a Google Play subscriber is told to cancel in Google Play',
      (tester) async {
    await _pump(tester, _sub('google'));
    expect(
        find.textContaining('cancel it in Google Play first'), findsOneWidget);
  });

  testWidgets('no store warning for web, ending or no subscriptions',
      (tester) async {
    for (final sub in [
      null,
      _sub('polar'),
      _sub('apple', ending: true),
      _sub('google', ending: true),
    ]) {
      await _pump(tester, sub);
      expect(find.textContaining('first, or it keeps renewing'), findsNothing);
      expect(find.textContaining('permanently removes your account'),
          findsOneWidget);
    }
  });
}
