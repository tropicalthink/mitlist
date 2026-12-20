import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/moments/catalogue.dart';
import 'package:mitlist/moments/ink.dart';
import 'package:mitlist/moments/moment.dart';
import 'package:mitlist/moments/moment_director.dart';
import 'package:mitlist/moments/pen.dart';
import 'package:mitlist/services/prompt_budget.dart';
import 'package:mitlist/theme/colors.dart';
import 'package:mitlist/utils/haptics.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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

  group('catalogue', () {
    test('every moment has a card that answers all four questions', () {
      for (final moment in momentSamples) {
        final card = momentCardFor(moment.kind);
        expect(card, isNotNull, reason: '${moment.kind} has no card');
        expect(card!.tier, moment.tier, reason: moment.kind);
      }
      final kinds = <String>{};
      for (final card in momentCatalogue) {
        expect(kinds.add(card.kind), isTrue, reason: 'two ${card.kind}');
        for (final answer in [
          card.what,
          card.forWhom,
          card.whyNow,
          card.next
        ]) {
          expect(answer.trim(), isNotEmpty, reason: card.kind);
        }
      }
    });
  });

  group('InkHand', () {
    test('the same id gives the same hand, within its ranges', () {
      expect(InkHand.of('sam'), InkHand.of('sam'));
      expect(InkHand.of('sam').seed, isNot(InkHand.of('mira').seed));
      for (var i = 0; i < 200; i++) {
        final hand = InkHand.of('user-$i');
        expect(hand.angle.abs(), lessThanOrEqualTo(6 * 3.1416 / 180));
        expect(hand.overshoot, inInclusiveRange(0.02, 0.12));
        expect(hand.taper, inInclusiveRange(0.25, 0.45));
        expect(hand.pace, inInclusiveRange(0.85, 1.2));
      }
      expect(InkHand.of(null), InkHand.plain);
    });
  });

  group('InkColor', () {
    test('every ink reads at 3:1 on its surface, light and dark', () {
      for (var i = 0; i < 12; i++) {
        final light = InkColor.of('u$i', Brightness.light,
            surface: MitlistColors.surfaceSoft);
        expect(InkColor.contrast(light, MitlistColors.surfaceSoft),
            greaterThanOrEqualTo(3));
        const darkSurface = Color(0xFF1A1714);
        final dark = InkColor.of('u$i', Brightness.dark, surface: darkSurface);
        expect(InkColor.contrast(dark, darkSurface), greaterThanOrEqualTo(3));
      }
    });
  });

  group('PenStroke', () {
    test('outlines grow with progress and are cached per hand', () {
      PenStroke.clearCache();
      final hand = InkHand.of('sam');
      final tick = PenStroke.of(hand, StrokeKind.tick, const Size(28, 28));
      expect(
          identical(
              tick, PenStroke.of(hand, StrokeKind.tick, const Size(28, 28))),
          isTrue);
      expect(tick.pathAt(0), isNull);
      final half = tick.pathAt(0.5)!.getBounds();
      final whole = tick.whole.getBounds();
      expect(whole.width, greaterThan(half.width));
      expect(identical(tick.pathAt(1), tick.pathAt(1)), isTrue);
      // The pen lingers at the turn: half the time covers less than
      // half... of the long stroke's speed-up, but always moves forward.
      var last = 0.0;
      for (var t = 0.0; t <= 1; t += 0.05) {
        final s = tick.arcAt(t);
        expect(s, greaterThanOrEqualTo(last));
        last = s;
      }
      // Two hands draw two different ticks.
      final other =
          PenStroke.of(InkHand.of('mira'), StrokeKind.tick, const Size(28, 28));
      expect(other.whole.getBounds(), isNot(whole));
    });

    test('strikes share strokes by width bucket', () {
      PenStroke.clearCache();
      final hand = InkHand.of('sam');
      final a = PenStroke.of(hand, StrokeKind.strike, const Size(100, 20));
      final b = PenStroke.of(hand, StrokeKind.strike, const Size(101, 20));
      expect(identical(a, b), isTrue);
    });
  });

  group('MomentDirector', () {
    late DateTime now;
    MomentDirector director({PromptBudget? prompts}) {
      SharedPreferences.setMockInitialValues({});
      return MomentDirector(
        prompts: prompts,
        userId: () => 'me',
        now: () => now,
        prefs: SharedPreferences.getInstance(),
      );
    }

    setUp(() => now = DateTime(2026, 12, 20, 10));

    test('tempo: the fifth tick in ten seconds plays three times as fast', () {
      final d = director();
      final speeds = [
        for (var i = 0; i < 5; i++)
          () {
            now = now.add(const Duration(seconds: 1));
            return d.play(ItemTicked('$i')).speed;
          }()
      ];
      expect(speeds.first, 1);
      expect(speeds.last, 3);
      now = now.add(const Duration(seconds: 30));
      expect(d.play(const ItemTicked('x')).speed, 1);
    });

    test('words: at most three a run, a Closed line once per thing a day',
        () async {
      final d = director();
      await Future<void>.delayed(Duration.zero);
      expect(d.play(const ListFinished('a')).words, isTrue);
      now = now.add(const Duration(seconds: 5));
      expect(d.play(const ListFinished('a')).words, isFalse);
      now = now.add(const Duration(seconds: 5));
      expect(d.play(const ListFinished('b')).words, isTrue);
      now = now.add(const Duration(seconds: 5));
      expect(d.play(const TripFinished('c')).words, isTrue);
      now = now.add(const Duration(seconds: 5));
      expect(d.play(const ListFinished('d')).words, isFalse);
    });

    test('words: five a day per person, across runs', () async {
      SharedPreferences.setMockInitialValues({'moment_words:me:2026-12-20': 5});
      final d = MomentDirector(
        userId: () => 'me',
        now: () => now,
        prefs: SharedPreferences.getInstance(),
      );
      await Future<void>.delayed(Duration.zero);
      expect(d.play(const ListFinished('a')).words, isFalse);
    });

    test('a line and a prompt never show together', () async {
      final prompts = PromptBudget(now: () => now);
      final d = director(prompts: prompts);
      await Future<void>.delayed(Duration.zero);
      expect(d.play(const ListFinished('a')).words, isTrue);
      expect(prompts.tryClaim(AppPrompt.widgetPromo), isFalse);
      now = now.add(const Duration(seconds: 30));
      expect(prompts.tryClaim(AppPrompt.widgetPromo), isTrue);
      expect(d.play(const ListFinished('b')).words, isFalse);
    });

    test('collisions: an Undo on stage keeps a Closed line quiet', () async {
      final d = director();
      await Future<void>.delayed(Duration.zero);
      d.noteToast(error: false);
      expect(d.play(const ListFinished('a')).words, isFalse);
      now = now.add(const Duration(seconds: 3));
      expect(d.play(const ListFinished('a')).words, isTrue);
    });

    test('haptics by tier', () async {
      // Earlier tests' success beats land late.
      await Future<void>.delayed(Haptics.successGap * 2);
      haptics.clear();
      final d = director();
      d.play(const Touch());
      d.play(const ItemTicked('i'));
      d.play(const HousemateTicked('i', 'sam'));
      d.play(const HousemateAdded('i', 'sam'));
      expect(haptics, ['HapticFeedbackType.selectionClick']);
      haptics.clear();
      // Someone moving in keeps its one buzz (D-84).
      d.play(const HousemateJoined('mira'));
      expect(haptics, ['HapticFeedbackType.lightImpact']);
      haptics.clear();
      d.play(const ListFinished('l'));
      await Future<void>.delayed(Haptics.successGap * 2);
      expect(haptics, [
        'HapticFeedbackType.lightImpact',
        'HapticFeedbackType.mediumImpact',
      ]);
    });

    test('bursts of housemates\' marks land without motion', () {
      final d = director();
      expect(d.arrivalsMove(1), isTrue);
      expect(d.arrivalsMove(3), isTrue);
      expect(d.arrivalsMove(4), isFalse);
      expect(d.arrivalsMove(1, reduceMotion: true), isFalse);
    });
  });

  group('Haptics.success', () {
    test('differs from medium: a light beat, then a firmer one', () async {
      await Haptics.success();
      expect(haptics, [
        'HapticFeedbackType.lightImpact',
        'HapticFeedbackType.mediumImpact',
      ]);
      haptics.clear();
      await Haptics.medium();
      expect(haptics, ['HapticFeedbackType.mediumImpact']);
    });

    test('the native pattern plays when the platform has one', () async {
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('me.mitlist/haptics'),
              (call) async {
        calls.add(call.method);
        return true;
      });
      expect(
          await Haptics.penStroke(const Duration(milliseconds: 300)), isTrue);
      await Haptics.success();
      expect(calls, ['penStroke', 'success']);
      expect(haptics, isEmpty);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
              const MethodChannel('me.mitlist/haptics'), null);
    });
  });
}
