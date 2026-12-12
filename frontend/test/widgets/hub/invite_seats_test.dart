import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/theme/accent.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/hub/invite_seats.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// A taken seat is the chosen accent with its own label colour on it, edged
/// by a hairline like any other container, in light and dark.
void main() {
  for (final accent in MitlistAccent.values) {
    for (final dark in [false, true]) {
      final theme =
          dark ? MitlistTheme.darkWith(accent) : MitlistTheme.lightWith(accent);
      final mode = '${accent.name} ${dark ? 'dark' : 'light'}';
      testWidgets('taken seats follow the accent and read in $mode',
          (tester) async {
        await tester.pumpWidget(MaterialApp(
          theme: theme,
          home: const Scaffold(body: InviteSeats(members: 2)),
        ));
        final cs = theme.colorScheme;

        final seats = tester
            .widgetList<Container>(find.descendant(
                of: find.byType(InviteSeats), matching: find.byType(Container)))
            .map((c) => c.decoration)
            .whereType<BoxDecoration>()
            .where((d) => d.shape == BoxShape.circle)
            .toList();
        expect(seats, hasLength(2));
        for (final seat in seats) {
          expect(seat.color, cs.primary);
          final border = seat.border! as Border;
          expect(border.top.width, 1);
          expect(border.top.color, cs.outlineVariant);
        }

        final icons = tester.widgetList<Icon>(find.descendant(
            of: find.byType(InviteSeats), matching: find.byType(Icon)));
        expect(icons, hasLength(2));
        for (final icon in icons) {
          expect(_contrast(icon.color!, cs.primary), greaterThanOrEqualTo(4.5));
        }
      });
    }
  }
}
