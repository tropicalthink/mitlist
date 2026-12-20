import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/moments/patina.dart';

import 'support.dart';

void main() {
  test('nothing new looks worn; nothing used looks new', () {
    expect([
      for (final n in [0, 1, 2, 3, 9, 10, 40]) patinaLevel(n)
    ], [
      0,
      0,
      0,
      1,
      1,
      2,
      2
    ]);
  });

  test('the house favourite: the most cooked, at least 5 times, no tie', () {
    expect(houseFavourite({'a': 7, 'b': 3}), 'a');
    expect(houseFavourite({'a': 4, 'b': 3}), isNull, reason: 'too few');
    expect(houseFavourite({'a': 7, 'b': 7}), isNull, reason: 'a tie');
    expect(houseFavourite({'a': 7, 'b': 7, 'c': 9}), 'c');
    expect(houseFavourite(const {}), isNull);
  });

  test('a recipe keeps its marks in one place on every platform', () {
    expect(patinaSeed('recipe-1'), patinaSeed('recipe-1'));
    expect(patinaSeed('recipe-1'), isNot(patinaSeed('recipe-2')));
  });

  for (final mode in PieceMode.values) {
    testWidgets('the wear paints, static, in ${mode.name}', (tester) async {
      await pumpPiece(
        tester,
        Builder(builder: (context) {
          final scheme = Theme.of(context).colorScheme;
          return SizedBox(
            width: 360,
            height: 64,
            child: CustomPaint(
              key: const ValueKey('patina'),
              painter: RecipePatinaPainter(
                level: 2,
                dogEar: true,
                seed: patinaSeed('r'),
                mark: scheme.onSurface.withValues(alpha: 0.06),
                flap: scheme.surfaceContainerHighest,
                fold: scheme.outlineVariant,
                paper: scheme.surface,
              ),
            ),
          );
        }),
        mode: mode,
      );
      expect(find.byKey(const ValueKey('patina')), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.hasScheduledFrame, isFalse,
          reason: 'patina never animates');
    });
  }
}
