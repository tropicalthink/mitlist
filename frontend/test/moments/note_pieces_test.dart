import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/moments/line_ink.dart';
import 'package:mitlist/moments/pieces/given_acorn.dart';
import 'package:mitlist/moments/pieces/ink_marker.dart';
import 'package:mitlist/moments/pieces/ink_stroke.dart';
import 'package:mitlist/moments/pieces/marked_words.dart';
import 'package:mitlist/moments/pieces/re_ink.dart';
import 'package:mitlist/moments/pieces/word_flow.dart';
import 'package:mitlist/widgets/brand/brand_mark.dart';

import 'support.dart';

/// The marker, the marked words and the sentences that rewrite themselves.
void main() {
  group('the marker', () {
    test('the same words are marked the same way, others are not', () {
      final seed = InkMarkerPainter.seedOf('Clean the bathroom');
      expect(InkMarkerPainter.seedOf('Clean the bathroom'), seed);
      const size = Size(180, 26);
      Rect of(int seed, [int line = 0, Size box = size]) =>
          InkMarkerPainter.outline(seed, line, box).getBounds();
      expect(of(seed), of(seed));
      expect(
          identical(InkMarkerPainter.outline(seed, 0, size),
              InkMarkerPainter.outline(seed, 0, size)),
          isTrue,
          reason: 'drawn once');
      expect(of(InkMarkerPainter.seedOf('Bins')), isNot(of(seed)));
      expect(of(seed, 1), isNot(of(seed)));
      // As wide as the words, and hardly past them.
      expect(of(seed).width, closeTo(180, 5));
      expect(of(seed).height, lessThanOrEqualTo(28));
    });

    test('longer words widen the stroke and keep its edges', () {
      final seed = InkMarkerPainter.seedOf('Bins');
      final short = InkMarkerPainter.outline(seed, 0, const Size(100, 26));
      final long = InkMarkerPainter.outline(seed, 0, const Size(140, 26));
      expect(long.getBounds().top, closeTo(short.getBounds().top, 0.01));
      expect(long.getBounds().left, closeTo(short.getBounds().left, 0.01));
    });

    test('what is kept stays within bounds', () {
      for (var i = 0; i < 400; i++) {
        InkMarkerPainter.outline(i, 0, Size(50.0 + i, 26));
      }
      expect(InkMarkerPainter.cachedCount, lessThanOrEqualTo(240));
    });
  });

  group('marked words', () {
    const style = TextStyle(fontSize: 20, height: 1.5);
    const words = TextSpan(text: 'Clean the bathroom upstairs', style: style);

    MarkedLines lines(double width) =>
        MarkedLines.of(words, maxWidth: width, scaler: TextScaler.noScaling);

    test('a stroke for each line, as long as its words', () {
      expect(lines(2000).lines, hasLength(1));
      final two = lines(330);
      expect(two.lines, hasLength(greaterThan(1)));
      expect(two.strokes(), hasLength(two.lines.length));
      expect(two.box.width, lessThanOrEqualTo(330));
    });

    test('before a comma the marker ends where the words do', () {
      final at = lines(2000);
      final pad = MarkedLines.pad(20);
      final end = pad + at.lines.single.right;
      expect(at.strokes().single.right - end, greaterThan(6));
      expect(at.strokes(closed: true).single.right - end, lessThan(5));
      expect(at.strokes(closed: true).single.left, at.strokes().single.left);
      // And the comma stands right there, not after the room of the marker.
      expect(at.box.width + MarkedLines.tail(20) - end, inInclusiveRange(0, 4));
    });

    for (final mode in PieceMode.values) {
      testWidgets('crossed off and taken back (${mode.name})', (tester) async {
        var crossed = false;
        var lifted = 0;
        late StateSetter set;
        await pumpPiece(
          tester,
          StatefulBuilder(builder: (context, setState) {
            set = setState;
            return MarkedWords(
              words: words,
              at: lines(330),
              marker: MarkerInk.of('sam',
                  theme: Theme.of(context), roster: const ['sam']),
              seed: 7,
              crossed: crossed,
              pen: LineInk.of(
                makerId: 'sam',
                meId: 'sam',
                roster: const ['sam'],
                theme: Theme.of(context),
              ),
              onCrossed: () => lifted++,
            );
          }),
          mode: mode,
        );
        set(() => crossed = true);
        await tester.pump();
        await tester.pumpAndSettle();
        expect(lifted, 1);
        expect(
          tester
              .widgetList<InkStroke>(find.byType(InkStroke))
              .every((s) => s.drawn),
          isTrue,
        );
        set(() => crossed = false);
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('of somebody who left it is paler, of nobody without colour',
        (tester) async {
      late ThemeData theme;
      await pumpPiece(tester, Builder(builder: (context) {
        theme = Theme.of(context);
        return const SizedBox();
      }));
      MarkerInk of(String? who, {Set<String> former = const {}}) =>
          MarkerInk.of(who,
              theme: theme, roster: const ['sam', 'lea'], former: former);
      expect(of('sam').color, isNot(of('lea').color));
      expect(of('sam', former: const {'sam'}).color, isNot(of('sam').color));
      expect(of(null).maker, isNull);
      final faded = of('sam').faded(theme).color;
      expect(faded, isNot(of('sam').color));
      double far(Color a) =>
          (a.computeLuminance() - theme.colorScheme.surface.computeLuminance())
              .abs();
      expect(far(faded), lessThan(far(of('sam').color)));
    });

    testWidgets('a merge clouds the guest’s marks into the person’s',
        (tester) async {
      final play = AnimationController(
          vsync: tester, duration: const Duration(seconds: 1));
      addTearDown(play.dispose);
      await pumpPiece(
        tester,
        Builder(
          builder: (context) => ReInk(
            progress: play,
            guestId: 'guest',
            personId: 'sam',
            roster: const ['sam', 'guest'],
            child: Builder(
              builder: (context) => MarkedWords(
                words: words,
                at: lines(2000),
                marker: MarkerInk.of('guest',
                    theme: Theme.of(context), roster: const ['sam', 'guest']),
                seed: 7,
              ),
            ),
          ),
        ),
      );
      final marker = tester
          .widgetList<CustomPaint>(find.descendant(
              of: find.byType(MarkedWords), matching: find.byType(CustomPaint)))
          .map((p) => p.painter)
          .whereType<InkMarkerPainter>()
          .single;
      expect(marker.reInk, isNotNull);
      expect(tester.takeException(), isNull);
    });
  });

  group('sentences', () {
    var words = <String>[];
    Map<Key, Offset> from = const {};
    late StateSetter set;

    Future<void> open(WidgetTester tester,
            {PieceMode mode = PieceMode.light, double width = 300}) =>
        pumpPiece(
          tester,
          SizedBox(
            width: width,
            child: StatefulBuilder(builder: (context, setState) {
              set = setState;
              return WordFlow(
                version: words.join(' '),
                lines: const [
                  FlowLine(height: 30, space: 6),
                  FlowLine(height: 30, space: 6, before: 10),
                ],
                from: from,
                children: [
                  for (final (i, word) in words.indexed)
                    if (word != '|')
                      FlowBit(
                        key: ValueKey(word),
                        paragraph: i < words.indexOf('|') ? 0 : 1,
                        place: word == '.' ? FlowPlace.tail : FlowPlace.word,
                        child: SizedBox(
                            width: word == '.' ? 6 : 80,
                            height: 20,
                            child: Text(word)),
                      ),
                ],
              );
            }),
          ),
          mode: mode,
        );

    RenderWordFlow flow(WidgetTester tester) =>
        tester.allRenderObjects.whereType<RenderWordFlow>().toSet().single;
    (Offset, double) picture(WidgetTester tester, String word) =>
        flow(tester).pictureOf(ValueKey(word));

    testWidgets('a word that stays glides, a new one comes up in its place',
        (tester) async {
      words = ['a', 'b', 'c', '|', 'd'];
      await open(tester);
      final (was, _) = picture(tester, 'c');
      set(() => words = ['a', 'new', '|', 'c', 'd']);
      await tester.pump();
      await tester.pump();
      final (start, _) = picture(tester, 'c');
      expect((start - was).distance, lessThan(1), reason: 'no jump');
      expect(picture(tester, 'new').$2, 0);
      // It can already be pressed where it is going to be.
      final place = tester.getCenter(find.text('c'));
      await tester.pump(const Duration(milliseconds: 120));
      final (half, _) = picture(tester, 'c');
      expect((half - was).distance, greaterThan(1));
      expect(tester.getCenter(find.text('c')), place);
      await tester.pumpAndSettle();
      expect(picture(tester, 'c').$2, 1);
      expect(picture(tester, 'new').$2, 1);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('rewritten again halfway, it goes on from where it is',
        (tester) async {
      words = ['a', 'b', 'c', '|', 'd'];
      await open(tester);
      set(() => words = ['c', '|', 'd', 'a', 'b']);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      final (half, _) = picture(tester, 'c');
      set(() => words = ['a', 'b', 'c', '|', 'd']);
      await tester.pump();
      final (then, _) = picture(tester, 'c');
      expect((then - half).distance, lessThan(1));
      await tester.pumpAndSettle();
    });

    testWidgets('dropped by hand, it comes from the hand', (tester) async {
      words = ['a', 'b', '|', 'c'];
      await open(tester);
      final hand =
          tester.getTopLeft(find.byType(WordFlow)) + const Offset(120, 180);
      set(() {
        words = ['a', '|', 'b', 'c'];
        from = {const ValueKey('b'): hand};
      });
      addTearDown(() => from = const {});
      await tester.pump();
      expect((picture(tester, 'b').$1 - const Offset(120, 180)).distance,
          lessThan(1));
      await tester.pumpAndSettle();
    });

    testWidgets('reduced motion: there at once', (tester) async {
      words = ['a', 'b', 'c', '|', 'd'];
      await open(tester, mode: PieceMode.reduced);
      set(() => words = ['new', 'c', '|', 'd']);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(picture(tester, 'new').$2, 1);
      expect(picture(tester, 'c').$1.dx, 86);
    });

    testWidgets('a full stop is never alone on a line', (tester) async {
      // Three words of 80 fill 252; the stop would still fit at 258.
      words = ['a', 'b', 'c', '.', '|'];
      await open(tester, width: 255);
      expect(tester.getTopLeft(find.text('c')).dy,
          tester.getTopLeft(find.text('.')).dy);
      expect(tester.getTopLeft(find.text('c')).dy,
          greaterThan(tester.getTopLeft(find.text('a')).dy));
    });
  });

  for (final mode in PieceMode.values) {
    testWidgets('an acorn lands where it stays, felt once (${mode.name})',
        (tester) async {
      final felt = <String>[];
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          felt.add('${call.arguments}');
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      Offset at() => tester.getTopLeft(find.byType(BrandAcorn));

      await pumpPiece(tester, const GivenAcorn(), mode: mode);
      final home = at();
      await tester.pumpAndSettle();
      expect(felt, isEmpty, reason: 'one given before is simply there');

      await pumpPiece(
          tester, GivenAcorn.thrown(from: home + const Offset(80, 0)),
          mode: mode);
      await tester.pump();
      if (mode == PieceMode.reduced) {
        expect(at(), home);
      } else {
        await tester.pump(const Duration(milliseconds: 230));
        expect(at().dy, lessThan(home.dy - 20), reason: 'over, not across');
        expect(at().dx, greaterThan(home.dx + 20));
        expect(felt, isEmpty);
      }
      await tester.pumpAndSettle();
      expect(at(), home);
      expect(felt, hasLength(1));

      // One somebody gives the reader is seen, not felt (D-84).
      felt.clear();
      await tester.pumpWidget(const SizedBox());
      await pumpPiece(tester, const GivenAcorn.dropped(), mode: mode);
      await tester.pumpAndSettle();
      expect(at(), home);
      expect(felt, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }
}
