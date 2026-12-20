import 'dart:ui' show PictureRecorder;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/activity_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/moments/ink.dart';
import 'package:mitlist/moments/line_ink.dart';
import 'package:mitlist/moments/pen.dart';
import 'package:mitlist/moments/pieces/ink_ring.dart';
import 'package:mitlist/moments/pieces/ink_stroke.dart';
import 'package:mitlist/moments/pieces/re_ink.dart';
import 'package:mitlist/moments/re_ink_host.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/presence_provider.dart';
import 'package:mitlist/providers/ripple_provider.dart';
import 'package:mitlist/theme/member_colors.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/utils/ripples.dart';
import 'package:mitlist/utils/thread_ledger.dart';
import 'package:mitlist/widgets/member_badge.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

/// Plan 072, phase 4: the household. Someone new is drawn into the roster
/// in their own ink; "That was me" re-inks a guest's marks once per
/// feature; someone who left keeps their ink, faded; and a balance that
/// reached zero while Money was closed meets the next time it opens.

ActivityLogModel _e(String id, String action,
        {String? user = 'sam', String? context, String? target}) =>
    ActivityLogModel(
      id: id,
      groupId: 'g1',
      userId: user,
      userName: user,
      action: action,
      entityType: 'member',
      entityId: id,
      context: context,
      targetUserId: target,
      createdAt: DateTime.utc(2026, 12, 10),
    );

const _guest = 'guest-otter';
const _sam = 'sam-ortiz';
const _roster = [_guest, _sam, 'me'];

void main() {
  group('ripples of the household', () {
    test('a rejoin is no new ink; a restore neither', () {
      final r = ripplesFromFeed([
        _e('1', 'member_joined', user: 'alex'),
        _e('2', 'member_joined', user: 'kim', context: 'rejoined'),
        _e('3', 'member_restored', target: 'lee'),
      ], me: 'me');
      expect([for (final x in r) (x.id, x.rejoined)],
          [('1', false), ('2', true), ('3', true)]);
    });

    test('the person whose guest it was sees the merge too', () {
      final r = ripplesFromFeed([
        _e('6', 'member_merged', user: 'me', target: 'guest'),
      ], me: 'me');
      expect(r.single.kind, RippleKind.merge);
      expect(r.single.otherId, 'guest');
    });

    test('someone new shows in the roster; a merge also re-inks the feed', () {
      expect(
          rippleFeatures[RippleKind.join], contains(RippleFeature.household));
      expect(rippleFeatures[RippleKind.merge],
          containsAll([RippleFeature.home, RippleFeature.household]));
      expect(rippleFeatures[RippleKind.leave],
          isNot(contains(RippleFeature.household)));
    });
  });

  group('the ring pen', () {
    test('goes once round and past, inside its box, the same every time', () {
      final hand = InkHand.of(_sam);
      final ring = PenStroke.of(hand, StrokeKind.ring, const Size.square(32));
      final bounds = ring.whole.getBounds();
      expect(bounds.left, greaterThan(-1));
      expect(bounds.top, greaterThan(-1));
      expect(bounds.right, lessThan(33));
      expect(bounds.bottom, lessThan(33));
      // Near where it began once it is whole: a ring, not an arc.
      expect((ring.tipAt(1) - ring.tipAt(0)).distance, lessThan(12));
      expect(
          identical(
              PenStroke.of(hand, StrokeKind.ring, const Size.square(32)), ring),
          isTrue);
    });
  });

  group('ink that stays', () {
    test('someone who left keeps their ink, faded, still readable', () {
      for (final theme in [MitlistTheme.light, MitlistTheme.dark]) {
        final surface = theme.colorScheme.surface;
        for (var i = 0; i < MemberColors.count; i++) {
          final id = 'member-$i';
          final full = LineInk.of(
            makerId: id,
            meId: 'me',
            roster: const [],
            theme: theme,
          ).ink;
          final faded = LineInk.of(
            makerId: id,
            meId: 'me',
            roster: const [],
            theme: theme,
            former: {id},
          ).ink;
          expect(faded, isNot(full));
          expect(InkColor.contrast(faded, surface), greaterThanOrEqualTo(3),
              reason: '${theme.brightness} slot $i');
        }
      }
    });

    test('a re-inked mark clouds a little mid-way and lands whole', () {
      const from = Color(0xFF2050A0);
      const to = Color(0xFFA03020);
      ReInk at(double t) => ReInk(
            guestId: _guest,
            personId: _sam,
            progress: AlwaysStoppedAnimation(t),
            child: const SizedBox(),
          );
      expect(at(0).blend(from, to), from);
      expect(at(1).blend(from, to), to);
      expect(at(0.5).blend(from, to).a, closeTo(0.7, 0.01));
      expect(at(1).coversHand(InkHand.of(_guest)), isTrue);
      expect(at(1).coversHand(InkHand.of('me')), isFalse);
    });
  });

  group('a balance seen', () {
    test('even since it was last seen: with whom', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      expect(BalanceSeen.read(prefs, 'me', 'g1'), isNull);
      await BalanceSeen.write(
          prefs, 'me', 'g1', const BalanceSeen(cents: -2000, withIds: {_sam}));
      final seen = BalanceSeen.read(prefs, 'me', 'g1');
      expect(seen?.cents, -2000);
      expect(BalanceSeen.evenSince(seen, 0), {_sam});
      expect(BalanceSeen.evenSince(seen, -500), isNull);
      expect(BalanceSeen.evenSince(const BalanceSeen(cents: 0), 0), isNull);
      expect(BalanceSeen.evenSince(null, 0), isNull);
    });
  });

  for (final mode in PieceMode.values) {
    testWidgets('a ring is drawn round someone new (${mode.name})',
        (tester) async {
      await pumpPiece(
        tester,
        const InkRing(
          userId: _sam,
          roster: _roster,
          play: true,
          child: MemberBadge(userId: _sam, initials: 'S', roster: _roster),
        ),
        mode: mode,
      );
      final stroke = find.byType(InkStroke);
      expect(stroke, findsOneWidget);
      await tester.pump();
      expect(tester.widget<InkStroke>(stroke).drawn, isTrue);
      await tester.pumpAndSettle();
      expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('no ring for someone already known', (tester) async {
    await pumpPiece(
      tester,
      const InkRing(
        userId: _sam,
        roster: _roster,
        play: false,
        child: MemberBadge(userId: _sam, initials: 'S', roster: _roster),
      ),
    );
    expect(find.byType(InkStroke), findsNothing);
  });

  group('That was me', () {
    final merge = Ripple(
      id: 'hc:9',
      kind: RippleKind.merge,
      at: DateTime.now().subtract(const Duration(hours: 1)),
      actorId: _sam,
      personId: _sam,
      otherId: _guest,
    );

    Future<ProviderContainer> host(WidgetTester tester,
        {PieceMode mode = PieceMode.light, List<Ripple>? ripples}) async {
      SharedPreferences.setMockInitialValues({
        RippleLedger.prefKey('me', 'g1'):
            RippleLedger(since: DateTime.utc(2026, 1, 1)).encode(),
      });
      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWith((ref) async => 'me'),
        householdRipplesProvider
            .overrideWith((ref, id) async => ripples ?? [merge]),
        // The guest stays in the roster as a former member: the colours'
        // slots are everyone who ever lived there.
        boardMembersProvider.overrideWith((ref, id) async => [
              GroupMemberProfile(
                  userId: _guest,
                  displayName: 'Happy Otter',
                  role: 'member',
                  leftAt: DateTime.utc(2026, 12, 1)),
              const GroupMemberProfile(
                  userId: _sam, displayName: 'Sam Ortiz', role: 'member'),
              const GroupMemberProfile(
                  userId: 'me', displayName: 'Me', role: 'member'),
            ]),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: pieceApp(
          const ReInkHost(
            groupId: 'g1',
            feature: RippleFeature.lists,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                MemberBadge(userId: _sam, initials: 'S', roster: _roster),
                MemberBadge(userId: 'me', initials: 'M', roster: _roster),
              ],
            ),
          ),
          mode: mode,
        ),
      ));
      return container;
    }

    /// The badge's colour as painted now: its circle, or while a merge
    /// plays, the colour its painter is at.
    Color badgeColour(WidgetTester tester, String initials) {
      final reInk = find.ancestor(
          of: find.text(initials),
          matching: find.byKey(const ValueKey('member-badge-reink')));
      if (reInk.evaluate().isNotEmpty) {
        final paint = tester.widget<CustomPaint>(reInk);
        final recorder = PictureRecorder();
        final canvas = _ColourCanvas(Canvas(recorder));
        paint.painter!.paint(canvas, const Size.square(24));
        recorder.endRecording();
        return canvas.first!;
      }
      final box = tester.widget<DecoratedBox>(find
          .ancestor(
              of: find.text(initials), matching: find.byType(DecoratedBox))
          .first);
      return (box.decoration as BoxDecoration).color!;
    }

    for (final mode in [PieceMode.light, PieceMode.dark]) {
      testWidgets(
          "the guest's marks cloud into the person's ink, once (${mode.name})",
          (tester) async {
        final container = await host(tester, mode: mode);
        final brightness =
            mode == PieceMode.dark ? Brightness.dark : Brightness.light;
        final guest = MemberColors.of(_guest, brightness, _roster).background;
        final sam = MemberColors.of(_sam, brightness, _roster).background;
        final mine = badgeColour(tester, 'M');
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        // Seen happening: the guest's colour first.
        expect(badgeColour(tester, 'S'), _near(guest));
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
        final mid = badgeColour(tester, 'S');
        expect(mid, isNot(_near(guest)));
        expect(mid, isNot(_near(sam)));
        expect(badgeColour(tester, 'M'), mine, reason: 'others never move');
        await tester.pumpAndSettle();
        expect(badgeColour(tester, 'S'), _near(sam));
        expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
        final ledger = container.read(rippleLedgerProvider('g1')).valueOrNull;
        expect(ledger?.seen[RippleFeature.lists], contains('hc:9'));
        expect(ledger?.seen[RippleFeature.chores], isNull,
            reason: 'each feature plays it on its own visit');
      });
    }

    testWidgets('reduced motion: told as seen, nothing moves', (tester) async {
      final container = await host(tester, mode: PieceMode.reduced);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('member-badge-reink')), findsNothing);
      final ledger = container.read(rippleLedgerProvider('g1')).valueOrNull;
      expect(ledger?.seen[RippleFeature.lists], contains('hc:9'));
    });

    testWidgets('nothing to re-ink: nothing runs', (tester) async {
      await host(tester, ripples: const []);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('member-badge-reink')), findsNothing);
      expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
      expect(find.byType(ReInk), findsOneWidget);
      expect(
          tester
              .element(find.text('S'))
              .dependOnInheritedWidgetOfExactType<ReInk>()
              ?.active,
          isFalse);
      // Keeps localizations in the test happy.
      expect(AppLocalizations.of(tester.element(find.text('S'))), isNotNull);
    });
  });
}

/// The same colour, give or take rounding in a lerp.
Matcher _near(Color c) => predicate<Color>(
    (x) =>
        (x.r - c.r).abs() < 0.004 &&
        (x.g - c.g).abs() < 0.004 &&
        (x.b - c.b).abs() < 0.004 &&
        (x.a - c.a).abs() < 0.004,
    'about $c');

/// Notes the first circle's colour drawn on it.
class _ColourCanvas implements Canvas {
  _ColourCanvas(this._inner);
  final Canvas _inner;
  Color? first;

  @override
  void drawCircle(Offset c, double radius, Paint paint) {
    first ??= paint.color;
    _inner.drawCircle(c, radius, paint);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
