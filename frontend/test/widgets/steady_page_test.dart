import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/app_bottom_sheet.dart';
import 'package:mitlist/widgets/steady_page.dart';

/// A sheet that is written on: what is written keeps its place while the
/// tray opens, the keyboard comes and goes, and the button is always there.
void main() {
  var lines = 3;
  var tray = 0.0;
  late StateSetter set;

  Future<void> open(WidgetTester tester) async {
    lines = 3;
    tray = 0;
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: MitlistTheme.light,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showAppBottomSheet<void>(
              context: context,
              title: 'New chore',
              bodyScrolls: false,
              body: StatefulBuilder(builder: (context, setState) {
                set = setState;
                return SteadyPage(
                  footAtRest: tray == 0,
                  least: 500,
                  page: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < lines; i++)
                        SizedBox(height: 50, child: Text('line $i')),
                    ],
                  ),
                  foot: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(height: tray),
                      const SizedBox(height: 60, child: Text('Add')),
                    ],
                  ),
                );
              }),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  double top(WidgetTester tester) => tester.getTopLeft(find.text('line 0')).dy;
  double button(WidgetTester tester) =>
      tester.getBottomLeft(find.text('Add')).dy;

  /// The page's first line in every frame until all is still.
  Future<Set<double>> tops(WidgetTester tester) async {
    final seen = <double>{};
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      seen.add(top(tester));
    }
    return seen;
  }

  testWidgets('the tray opens and closes: nothing written moves by a pixel',
      (tester) async {
    await open(tester);
    final before = top(tester);
    for (final height in [90.0, 180.0, 60.0, 0.0]) {
      set(() => tray = height);
      expect(await tops(tester), {before}, reason: 'a tray of $height');
      expect(button(tester), lessThanOrEqualTo(844));
    }
  });

  testWidgets('the keyboard: the button stands above it, the page stays up',
      (tester) async {
    await open(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    expect(button(tester), lessThanOrEqualTo(844 - 320));
    final up = top(tester);
    tester.view.viewInsets = FakeViewPadding.zero;
    expect(await tops(tester), {up},
        reason: 'it does not fall after the keyboard');
  });

  testWidgets('it grows only once more is written than there is room for',
      (tester) async {
    await open(tester);
    final before = top(tester);
    set(() => lines = 7);
    await tester.pumpAndSettle();
    expect(top(tester), before);
    set(() => lines = 11);
    await tester.pumpAndSettle();
    expect(top(tester), lessThan(before));
    expect(tester.getBottomLeft(find.text('line 10')).dy,
        lessThanOrEqualTo(tester.getTopLeft(find.text('Add')).dy));
    // And past the screen it scrolls.
    set(() => lines = 40);
    await tester.pumpAndSettle();
    expect(top(tester), greaterThan(0));
    expect(button(tester), lessThanOrEqualTo(844));
    await tester.drag(find.text('line 5'), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(button(tester), lessThanOrEqualTo(844));
  });
}
