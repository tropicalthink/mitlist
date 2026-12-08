import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/screens/auth/verify_email_screen.dart';

import 'link_over_session_harness.dart';

void main() {
  resetSharedSession();

  testWidgets(
      'a verify link for bob, opened while alice is signed in, shows none of '
      "alice's households",
      timeout: const Timeout(Duration(seconds: 60)), (tester) async {
    final (container, db) = (await tester.runAsync(aliceSignedIn))!;
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    expect(await householdsOnScreen(tester, container), ['gA']);

    await pumpScreen(
        tester, container, const VerifyEmailScreen(token: 'code-for-bob'));
    await settle(tester);

    expect(await householdsOnScreen(tester, container), ['gB']);
  });
}
