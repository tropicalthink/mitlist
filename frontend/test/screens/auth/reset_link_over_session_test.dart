import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/screens/auth/reset_password_screen.dart';
import 'package:mitlist/widgets/app_button.dart';

import 'link_over_session_harness.dart';

void main() {
  resetSharedSession();

  testWidgets(
      'a reset link for bob, opened while alice is signed in, shows none of '
      "alice's households",
      timeout: const Timeout(Duration(seconds: 60)), (tester) async {
    final (container, db) = (await tester.runAsync(aliceSignedIn))!;
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    expect(await householdsOnScreen(tester, container), ['gA']);

    await pumpScreen(
        tester, container, const ResetPasswordScreen(token: 'code-for-bob'));
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Correct-horse-battery-9');
    await tester.enterText(fields.at(1), 'Correct-horse-battery-9');
    await tester.tap(find.byType(AppButton).first);
    await settle(tester);

    expect(await householdsOnScreen(tester, container), ['gB']);
  });
}
