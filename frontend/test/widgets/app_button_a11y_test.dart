import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/brand/brand_spinner.dart';

Widget _host(Widget child) => MaterialApp(
      theme: MitlistTheme.light,
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  testWidgets('a button does not grow while it works', (tester) async {
    for (final icon in [null, const SizedBox.square(dimension: 20)]) {
      Future<Size> size({required bool loading}) async {
        await tester.pumpWidget(_host(AppButton(
            text: 'Shop for this week',
            icon: icon,
            isLoading: loading,
            onPressed: () {})));
        await tester.pump(const Duration(milliseconds: 400));
        return tester.getSize(find.byType(AppButton));
      }

      final idle = await size(loading: false);
      expect(await size(loading: true), idle);
      expect(find.byType(BrandSpinner), findsOneWidget);
    }
  });

  // "Share this list" lost the keyboard to the line above it while it worked.
  testWidgets('the keyboard stays on a button while it works', (tester) async {
    var presses = 0;
    Future<void> show({required bool loading}) => tester.pumpWidget(_host(
          Column(children: [
            const TextField(),
            AppButton(
                text: 'Share', isLoading: loading, onPressed: () => presses++),
          ]),
        ));
    await show(loading: false);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final onButton = FocusManager.instance.primaryFocus;
    await show(loading: true);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, onButton);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(presses, 0, reason: 'it is still working');
    await show(loading: false);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(presses, 1);
  });

  testWidgets('a screen reader hears a button, and whether it is enabled',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_host(Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppButton(text: 'Sign in', onPressed: () {}),
        const AppButton(text: 'Create'),
      ],
    )));

    expect(
      tester.getSemantics(find.text('Sign in')),
      isSemantics(label: 'Sign in', isButton: true, isEnabled: true),
    );
    expect(
      tester.getSemantics(find.text('Create')),
      isSemantics(
          label: 'Create',
          isButton: true,
          hasEnabledState: true,
          isEnabled: false),
    );
    handle.dispose();
  });

  testWidgets('Tab reaches the button and Enter or Space presses it',
      (tester) async {
    var presses = 0;
    await tester.pumpWidget(_host(AppButton(
      text: 'Join',
      onPressed: () => presses++,
    )));

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(presses, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(presses, 2);
  });

  testWidgets('a disabled or busy button ignores the keyboard', (tester) async {
    var presses = 0;
    await tester.pumpWidget(_host(AppButton(
      text: 'Join',
      isLoading: true,
      onPressed: () => presses++,
    )));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(presses, 0);
  });
}
