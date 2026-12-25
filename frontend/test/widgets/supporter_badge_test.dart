import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/brand/brand_mark.dart';
import 'package:mitlist/widgets/supporter_badge.dart';

import '../support/pixels.dart';

/// A supporter's mark is the acorn, in the viewer's accent, and still says
/// "Supporter".
void main() {
  Widget page(Widget child, {bool dark = false}) => MaterialApp(
        theme: dark ? MitlistTheme.dark : MitlistTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: Center(child: child)),
      );

  testWidgets('it is the acorn in the accent, and says what it is',
      (tester) async {
    final semantics = tester.ensureSemantics();
    for (final dark in [false, true]) {
      await tester.pumpWidget(page(const SupporterBadge(), dark: dark));
      final acorn = tester.widget<BrandAcorn>(find.byType(BrandAcorn));
      final context = tester.element(find.byType(BrandAcorn));
      expect(acorn.ink, MitlistTones.of(context).primaryText);
      expect(acorn.size, 14);
      expect(tester.getSize(find.byType(SupporterBadge)), const Size(14, 14));
      expect(find.bySemanticsLabel('Supporter'), findsOneWidget);
      expect(find.byTooltip('Supporter'), findsOneWidget);
    }
    semantics.dispose();
  });

  testWidgets('the acorn is as high as its box and stands in its middle',
      (tester) async {
    const side = 48;
    // The rows and columns with ink on them: (top, bottom, left, right).
    Future<(int, int, int, int)> inked(Widget acorn) async {
      final pixels =
          await pixelsOf(tester, acorn, const Size.square(side * 1.0));
      var top = side, bottom = -1, left = side, right = -1;
      for (var y = 0; y < side; y++) {
        for (var x = 0; x < side; x++) {
          final at = (y * side + x) * 4;
          // Paper is light in every channel.
          if (pixels[at + 2] > 200) continue;
          if (y < top) top = y;
          if (y > bottom) bottom = y;
          if (x < left) left = x;
          if (x > right) right = x;
        }
      }
      return (top, bottom, left, right);
    }

    const ink = Color(0xFF000000);
    final one = await inked(const BrandAcorn(size: side * 1.0, ink: ink));
    expect(one.$1, lessThanOrEqualTo(1));
    expect(one.$2, greaterThanOrEqualTo(side - 2));
    expect((one.$3 + one.$4) / 2, closeTo(side / 2, 1.5));
    // In its own colours it takes the same room.
    final own = await inked(const BrandAcorn(size: side * 1.0));
    expect(own.$1, lessThanOrEqualTo(1));
    expect(own.$2, greaterThanOrEqualTo(side - 2));
  });
}
