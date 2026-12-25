import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/screens/auth/session_bootstrap_screen.dart';
import 'package:mitlist/widgets/brand/brand_mark.dart';
import 'package:mitlist/widgets/brand/brand_spinner.dart';

void main() {
  testWidgets(
      'the squirrel and the name stand in the very middle, where the '
      'browser\'s loading page has them', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(const MaterialApp(home: SessionBootstrapScreen()));
    await tester.pump(const Duration(seconds: 1));
    final mark = find.byType(BrandLockup);
    expect(tester.getCenter(mark), const Offset(180, 380));
    expect(tester.getSize(mark).height, SessionBootstrapScreen.markHeight);
    // The spinner: 24 big, 50 under the middle, as web/index.html has it
    // (#loading .spin; test/web/brand_on_the_page_test.dart).
    expect(tester.getRect(find.byType(BrandSpinner)),
        const Rect.fromLTWH(168, 430, 24, 24));
    expect(find.bySemanticsLabel('mitlist'), findsOneWidget);
    semantics.dispose();
  });
}
