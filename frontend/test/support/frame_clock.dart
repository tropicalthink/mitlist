import 'package:flutter_test/flutter_test.dart';

/// Pumps frames of [step] until [done] holds and returns the fake time that
/// took, in milliseconds. The harness the motion tests measure with: it reads
/// what is on screen, so it counts every delay, curve and stagger in between.
Future<int> pumpUntil(
  WidgetTester tester,
  bool Function() done, {
  Duration step = const Duration(milliseconds: 16),
  Duration limit = const Duration(seconds: 10),
}) async {
  var elapsed = Duration.zero;
  while (!done()) {
    if (elapsed >= limit) {
      fail('still waiting after ${limit.inMilliseconds} ms');
    }
    await tester.pump(step);
    elapsed += step;
  }
  return elapsed.inMilliseconds;
}
