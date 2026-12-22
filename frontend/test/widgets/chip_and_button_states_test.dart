import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/chip.dart';

Widget _app(Widget child) => MaterialApp(
      theme: MitlistTheme.light,
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  testWidgets('a chip tells a screen reader it is a button and if it is on',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(
      AppChip(label: 'Produce', selected: true, onSelected: (_) {}),
    ));

    expect(
      tester.getSemantics(find.byType(AppChip)),
      matchesSemantics(
        label: 'Produce',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets(
      'a disabled primary button keeps its shape: same size, a solid fill, '
      'so turning on does not make it jump', (tester) async {
    await tester.pumpWidget(_app(Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppButton(
          key: const ValueKey('on'),
          text: 'Finish trip',
          onPressed: () {},
        ),
        const AppButton(
          key: ValueKey('off'),
          text: 'Finish trip',
          onPressed: null,
        ),
      ],
    )));

    final on = tester.getSize(find.byKey(const ValueKey('on')));
    final off = tester.getSize(find.byKey(const ValueKey('off')));
    expect(off, on);

    final box = tester.widget<AnimatedContainer>(find.descendant(
      of: find.byKey(const ValueKey('off')),
      matching: find.byType(AnimatedContainer),
    ));
    final decoration = box.decoration! as BoxDecoration;
    final surface = MitlistTheme.light.colorScheme.surface;
    // A filled block, not an empty outline that reads like a text field.
    expect(decoration.color, isNot(surface));
    expect(decoration.color!.a, 1.0);
  });
}
