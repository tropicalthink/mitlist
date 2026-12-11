import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/chip.dart';

// A chip with a long name (a supply, a zone, a housemate) stays on one line
// inside the row it sits in, cut with an ellipsis, instead of overflowing it.

void main() {
  testWidgets('a 60-character chip fits a 312-wide row on one line',
      (tester) async {
    const label =
        'Extra large eco-friendly laundry detergent refill pouch, 2 l';
    expect(label.length, 60);

    await tester.pumpWidget(MaterialApp(
      theme: MitlistTheme.light,
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 312,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                AppChip(label: label, onSelected: (_) {}),
                AppChip(label: 'Bathroom', onSelected: (_) {}),
              ],
            ),
          ),
        ),
      ),
    ));
    await tester.pump();

    expect(tester.takeException(), isNull);
    final chip = tester.getSize(find.byType(AppChip).first);
    expect(chip.width, lessThanOrEqualTo(312));
    final text = tester.widget<Text>(find.descendant(
        of: find.byType(AppChip).first, matching: find.byType(Text)));
    expect(text.maxLines, 1);
    expect(text.overflow, TextOverflow.ellipsis);
  });
}
