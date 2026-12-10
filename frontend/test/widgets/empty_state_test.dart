import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/empty_state.dart';

void main() {
  testWidgets('an empty state is text and one action, with no box (D-20)',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: MitlistTheme.light,
        home: Scaffold(
          body: AppEmptyState(
            title: 'No lists yet',
            description: 'Start one for the next shop.',
            action: TextButton(onPressed: () {}, child: const Text('New list')),
          ),
        ),
      ),
    );

    expect(find.text('No lists yet'), findsOneWidget);
    expect(find.text('Start one for the next shop.'), findsOneWidget);
    expect(find.text('New list'), findsOneWidget);
    final boxes = tester.widgetList<Container>(
      find.descendant(
        of: find.byType(AppEmptyState),
        matching: find.byType(Container),
      ),
    );
    expect(
      boxes.where((c) => c.decoration != null || c.color != null),
      isEmpty,
    );
    expect(
      find.descendant(
        of: find.byType(AppEmptyState),
        matching: find.byType(DecoratedBox),
      ),
      findsNothing,
    );
  });
}
