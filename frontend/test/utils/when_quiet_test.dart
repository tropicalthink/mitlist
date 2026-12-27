import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/when_quiet.dart';

void main() {
  testWidgets('waits until nothing has been drawn for a moment',
      (tester) async {
    await tester.pumpWidget(const SizedBox());
    var done = 0;
    final quiet = WhenQuiet(() => done++);

    for (var i = 0; i < 10; i++) {
      await tester.pumpWidget(SizedBox(key: ValueKey(i)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(done, 0, reason: 'something was drawn all the time');

    await tester.binding.delayed(const Duration(milliseconds: 700));
    expect(done, 1);
    await tester.binding.delayed(const Duration(seconds: 20));
    expect(done, 1);
    quiet.cancel();
  });

  testWidgets('a page that never rests does not hold it for ever',
      (tester) async {
    await tester.pumpWidget(const CircularProgressIndicator());
    var done = 0;
    final quiet = WhenQuiet(() => done++);
    for (var i = 0; i < 75; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(done, 0);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(done, 1);
    quiet.cancel();
  });

  testWidgets('cancelled, it does nothing', (tester) async {
    await tester.pumpWidget(const SizedBox());
    var done = 0;
    WhenQuiet(() => done++).cancel();
    await tester.binding.delayed(const Duration(seconds: 20));
    expect(done, 0);
  });
}
