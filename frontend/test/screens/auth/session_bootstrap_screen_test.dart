import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/screens/auth/session_bootstrap_screen.dart';
import 'package:mitlist/widgets/brand/brand_mark.dart';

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
    expect(tester.getTopLeft(find.byType(CircularProgressIndicator)).dy,
        greaterThan(tester.getBottomLeft(mark).dy));
    expect(find.bySemanticsLabel('mitlist'), findsOneWidget);
    semantics.dispose();
  });
}
