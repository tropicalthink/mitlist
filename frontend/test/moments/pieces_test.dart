import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/moments/ink.dart';
import 'package:mitlist/moments/pen.dart';
import 'package:mitlist/moments/pieces/closing_line.dart';
import 'package:mitlist/moments/pieces/ink_arrival.dart';
import 'package:mitlist/moments/pieces/ink_check.dart';
import 'package:mitlist/moments/pieces/ink_stroke.dart';
import 'package:mitlist/moments/pieces/keepsake_note.dart';
import 'package:mitlist/moments/pieces/rolling_figure.dart';
import 'package:mitlist/moments/pieces/settle_move.dart';
import 'package:mitlist/utils/haptics.dart';

import 'support.dart';

/// Each of the six pieces in light, dark and reduced motion: it reaches its
/// end state, and at rest nothing is scheduled (law 7: zero cost idle).
void main() {
  final haptics = <String>[];
  setUp(() {
    haptics.clear();
    Haptics.resetNative();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        haptics.add(call.arguments as String);
      }
      return null;
    });
  });

  for (final mode in PieceMode.values) {
    group(mode.name, () {
      testWidgets('InkCheck draws the tick and comes to rest', (tester) async {
        var value = false;
        late StateSetter set;
        await pumpPiece(
          tester,
          StatefulBuilder(builder: (context, setState) {
            set = setState;
            return InkCheck(
              value: value,
              hand: InkHand.of('sam'),
              ink: const Color(0xFF7A3E9D),
              onChanged: (v) => setState(() => value = v),
            );
          }),
          mode: mode,
        );
        await tester.tap(find.byType(InkCheck));
        // The value is taken in the frame of the tap.
        expect(value, isTrue);
        await tester.pump();
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);
        // One haptic for the tick, on the pen's lift (or at once, reduced).
        expect(haptics.where((h) => h.contains('lightImpact')), hasLength(1));
        set(() => value = false);
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);
      });

      testWidgets('InkStroke strike and underline reach their end',
          (tester) async {
        for (final kind in [StrokeKind.strike, StrokeKind.underline]) {
          var drawn = false;
          late StateSetter set;
          await pumpPiece(
            tester,
            StatefulBuilder(builder: (context, setState) {
              set = setState;
              return InkStroke(
                kind: kind,
                drawn: drawn,
                hand: InkHand.of('mira'),
                ink: const Color(0xFF2E6B4F),
                size: const Size(160, 12),
              );
            }),
            mode: mode,
          );
          set(() => drawn = true);
          await tester.pumpAndSettle();
          expect(tester.binding.hasScheduledFrame, isFalse);
        }
      });

      testWidgets('SettleMove grows and glides to its place', (tester) async {
        var settled = false;
        await pumpPiece(
          tester,
          SettleMove(
            from: const Offset(0, 0),
            onSettled: () => settled = true,
            child: const SizedBox(width: 200, height: 44, child: Text('Milk')),
          ),
          mode: mode,
        );
        await tester.pumpAndSettle();
        expect(settled, isTrue);
        expect(tester.getSize(find.byType(SettleMove)).height, 44);
      });

      testWidgets('RollingFigure rolls to the new figure', (tester) async {
        var text = '€12.40';
        var locked = 0;
        late StateSetter set;
        await pumpPiece(
          tester,
          StatefulBuilder(builder: (context, setState) {
            set = setState;
            return RollingFigure(
              text: text,
              style: const TextStyle(fontSize: 20),
              onLocked: () => locked++,
            );
          }),
          mode: mode,
        );
        set(() => text = '€19.85');
        await tester.pump(const Duration(milliseconds: 50));
        final still = mode == PieceMode.reduced;
        expect(locked, still ? 1 : 0, reason: 'still turning');
        expect(
            find.descendant(
                of: find.byType(RollingFigure),
                matching: find.byType(CustomPaint)),
            still ? findsNothing : findsOneWidget);
        await tester.pumpAndSettle();
        expect(locked, 1);
        expect(find.text('€19.85'), findsOneWidget);
        expect(find.bySemanticsLabel('€19.85'), findsOneWidget,
            reason: 'still read out once it has rolled');
        expect(tester.binding.hasScheduledFrame, isFalse);
      });

      testWidgets('InkArrival names the housemate, then lets go',
          (tester) async {
        await pumpPiece(
          tester,
          const InkArrival(
            name: 'Sam',
            ink: Color(0xFF7A3E9D),
            show: true,
            announcement: 'Milk ticked by Sam',
            child: SizedBox(width: 300, height: 44),
          ),
          mode: mode,
        );
        await tester.pump();
        if (mode == PieceMode.reduced) {
          expect(find.text('Sam'), findsNothing);
        } else {
          expect(find.text('Sam'), findsOneWidget);
        }
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);
        // No haptic: it was not the person's hand.
        expect(haptics, isEmpty);
      });

      // Over half a price it read "€ Alex".
      testWidgets('InkArrival takes the whole place of a short price',
          (tester) async {
        await pumpPiece(
          tester,
          const InkArrival(
            name: 'Al',
            ink: Color(0xFF7A3E9D),
            show: true,
            child: SizedBox(width: 300, height: 44),
          ),
          mode: mode,
        );
        await tester.pump();
        if (mode == PieceMode.reduced) return;
        final backdrop = find
            .ancestor(of: find.text('Al'), matching: find.byType(Container))
            .first;
        expect(tester.getSize(backdrop).width, greaterThanOrEqualTo(96));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
      });

      testWidgets('ClosingLine draws its line, then says its words',
          (tester) async {
        await pumpPiece(
          tester,
          SizedBox(
            width: 360,
            child: ClosingLine(
              hand: InkHand.of('sam'),
              ink: const Color(0xFF7A3E9D),
              text: 'All 14 done.',
            ),
          ),
          mode: mode,
        );
        await tester.pumpAndSettle();
        expect(find.text('All 14 done.'), findsOneWidget);
        expect(tester.binding.hasScheduledFrame, isFalse);
      });

      testWidgets('KeepsakeNote shows its words', (tester) async {
        await pumpPiece(
          tester,
          const KeepsakeNote(text: 'One month in Linden Street.'),
          mode: mode,
        );
        expect(find.text('One month in Linden Street.'), findsOneWidget);
      });
    });
  }
}
