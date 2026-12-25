import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/widgets/shell_branch_switcher.dart';

Widget _harness({
  required int index,
  bool reducedMotion = false,
  bool animate = true,
  TextDirection direction = TextDirection.ltr,
}) {
  return MediaQuery(
    data: MediaQueryData(disableAnimations: reducedMotion),
    child: Directionality(
      textDirection: direction,
      child: ShellBranchSwitcher(
        index: index,
        animate: animate,
        child: Text('branch $index'),
      ),
    ),
  );
}

double _dx(WidgetTester tester) => tester
    .widget<Transform>(find.byType(Transform).first)
    .transform
    .getTranslation()
    .x;

/// Counts how often it is made: a branch that is lifted out and put back
/// keeps its state, but is built again.
class _Branch extends StatelessWidget {
  const _Branch({required super.key, required this.onBuild});
  final VoidCallback onBuild;

  @override
  Widget build(BuildContext context) {
    // As every screen does; what is moved is built again for this.
    Directionality.of(context);
    onBuild();
    return const Text('all tabs');
  }
}

void main() {
  testWidgets('sits still until the branch changes', (tester) async {
    await tester.pumpWidget(_harness(index: 0));
    await tester.pumpAndSettle();

    expect(find.text('branch 0'), findsOneWidget);
    expect(_dx(tester), 0);
  });

  testWidgets('slides a later branch in from the leading side', (tester) async {
    await tester.pumpWidget(_harness(index: 0));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_harness(index: 2));
    await tester.pump(const Duration(milliseconds: 20));

    final dx = _dx(tester);
    expect(dx, greaterThan(0));
    expect(dx, lessThanOrEqualTo(ShellBranchSwitcher.travel));
    // There to read from the first frame: it slides, it does not fade.
    expect(find.byType(Opacity), findsNothing);
    expect(find.byType(FadeTransition), findsNothing);
  });

  testWidgets('slides the other way when moving back', (tester) async {
    await tester.pumpWidget(_harness(index: 3));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_harness(index: 1));
    await tester.pump(const Duration(milliseconds: 20));

    expect(_dx(tester), lessThan(0));
  });

  testWidgets('mirrors the travel direction in RTL', (tester) async {
    await tester.pumpWidget(_harness(index: 0, direction: TextDirection.rtl));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_harness(index: 2, direction: TextDirection.rtl));
    await tester.pump(const Duration(milliseconds: 20));

    expect(_dx(tester), lessThan(0));
  });

  testWidgets('settles in place', (tester) async {
    await tester.pumpWidget(_harness(index: 0));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_harness(index: 2));
    await tester.pumpAndSettle();

    expect(find.text('branch 2'), findsOneWidget);
    expect(_dx(tester), 0);
  });

  testWidgets('does not slide while the shell is restoring the last tab',
      (tester) async {
    await tester.pumpWidget(_harness(index: 0, animate: false));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_harness(index: 3, animate: false));
    await tester.pump();

    expect(find.text('branch 3'), findsOneWidget);
    expect(_dx(tester), 0);
  });

  testWidgets('with reduced motion the branch arrives instantly',
      (tester) async {
    await tester.pumpWidget(_harness(index: 0, reducedMotion: true));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_harness(index: 4, reducedMotion: true));
    await tester.pump();

    expect(find.text('branch 4'), findsOneWidget);
    expect(_dx(tester), 0);
  });

  testWidgets('the tabs are not built again for the slide', (tester) async {
    var builds = 0;
    final tabs = _Branch(key: GlobalKey(), onBuild: () => builds++);
    Widget shell(int index, {bool animate = true}) => Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(),
            child: ShellBranchSwitcher(
                index: index, animate: animate, child: tabs),
          ),
        );
    await tester.pumpWidget(shell(0, animate: false));
    // The launch is over and motion is on; a tap; the slide ends.
    await tester.pumpWidget(shell(0));
    await tester.pumpWidget(shell(2));
    await tester.pumpAndSettle();
    expect(builds, 1);
  });
}
