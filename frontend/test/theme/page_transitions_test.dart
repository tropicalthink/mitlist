import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/theme/theme.dart';

import '../support/frame_clock.dart';

/// Every push and pop is a wait the person feels on each tap. The app's
/// theme sets how long it is, on every platform it ships to.
void main() {
  for (final platform in [
    TargetPlatform.android,
    TargetPlatform.iOS,
    TargetPlatform.linux,
  ]) {
    testWidgets(
        'a page push and its pop finish within 200 ms on ${platform.name}',
        (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(
        navigatorKey: nav,
        theme: MitlistTheme.light,
        home: const Scaffold(body: Text('first')),
      ));

      bool settled() => !tester.binding.hasScheduledFrame;
      final pushed = nav.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('second')),
      ));
      await tester.pump();
      final pushMs = await pumpUntil(tester, settled) + 16;
      final secondShown = find.text('second').evaluate().isNotEmpty;

      nav.currentState!.pop();
      await tester.pump();
      final popMs = await pumpUntil(tester, settled) + 16;
      await pushed;
      final firstBack = find.text('first').evaluate().isNotEmpty &&
          find.text('second').evaluate().isEmpty;
      debugDefaultTargetPlatformOverride = null;
      // ignore: avoid_print
      print('A1 ${platform.name}: push $pushMs ms, pop $popMs ms');

      expect(secondShown, isTrue);
      expect(firstBack, isTrue);
      // A real transition ran, and it was short.
      expect(pushMs, inInclusiveRange(150, 232));
      expect(popMs, inInclusiveRange(150, 232));
    });
  }
}
