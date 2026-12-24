// Plan 072, law 7: "That was me" re-inks a guest's marks across a 500-line
// list. The merge starts and ends with one rebuild of the marks it covers;
// in between only those marks repaint (no line is rebuilt or laid out), the
// worst frame stays within budget, and once it has settled nothing runs.
// Prints its numbers.

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/moments/ink.dart';
import 'package:mitlist/moments/pieces/ink_check.dart';
import 'package:mitlist/moments/pieces/ink_strike_text.dart';
import 'package:mitlist/moments/re_ink_host.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/presence_provider.dart';
import 'package:mitlist/providers/ripple_provider.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/utils/ripples.dart';
import 'package:mitlist/widgets/member_badge.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'perf_probe.dart';

const _lines = 500;
const _guest = 'guest-otter';
const _sam = 'sam-ortiz';
const _roster = [_guest, _sam, 'me', 'kim'];

/// One ticked line as a list draws it: the maker's tick, the faint strike
/// through the words, and their badge.
class _Line extends StatelessWidget {
  const _Line(this.i);
  final int i;

  @override
  Widget build(BuildContext context) {
    final maker = switch (i % 4) {
      0 => _guest,
      1 => _sam,
      2 => 'me',
      _ => 'kim',
    };
    final theme = Theme.of(context);
    final ink = InkColor.of(maker, theme.brightness,
        roster: _roster, surface: theme.colorScheme.surface);
    final hand = InkHand.of(maker);
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          InkCheck(value: true, hand: hand, ink: ink, animate: false),
          Expanded(
            child: InkStrikeText(
              text: 'Item $i',
              struck: true,
              style: theme.textTheme.bodyLarge,
              hand: hand,
              ink: ink,
              animate: false,
            ),
          ),
          MemberBadge(userId: maker, initials: 'X', roster: _roster),
        ],
      ),
    );
  }
}

void main() {
  testWidgets(
      'a merge re-inks a 500-line list within the frame budget and costs '
      'nothing at rest', (tester) async {
    SharedPreferences.setMockInitialValues({
      RippleLedger.prefKey('me', 'g1'):
          RippleLedger(since: DateTime.utc(2026, 1, 1)).encode(),
    });
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final merge = Ripple(
      id: 'hc:1',
      kind: RippleKind.merge,
      at: DateTime.now().subtract(const Duration(hours: 1)),
      actorId: _sam,
      personId: _sam,
      otherId: _guest,
    );
    final container = ProviderContainer(overrides: [
      currentUserIdProvider.overrideWith((ref) async => 'me'),
      householdRipplesProvider.overrideWith((ref, id) async => [merge]),
      boardMembersProvider.overrideWith((ref, id) async => [
            for (final id in _roster)
              GroupMemberProfile(userId: id, displayName: id, role: 'member'),
          ]),
    ]);
    addTearDown(container.dispose);
    final builds = BuildCounter()..start();
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: MitlistTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ReInkHost(
            groupId: 'g1',
            feature: RippleFeature.lists,
            child: ListView.builder(
              itemCount: _lines,
              itemBuilder: (context, i) => _Line(i),
            ),
          ),
        ),
      ),
    ));
    final onScreen = builds.of('_Line');
    builds.start();

    final frames = <int>[];
    final watch = Stopwatch();
    // The hold, the cloud and the settle.
    for (var i = 0; i < 150; i++) {
      watch
        ..reset()
        ..start();
      await tester.pump(const Duration(milliseconds: 16));
      frames.add(watch.elapsedMicroseconds);
    }
    builds.stop();
    frames.sort();
    final worst = frames.last / 1000;
    final p90 = frames[(frames.length * 0.9).floor()] / 1000;
    // ignore: avoid_print
    print('PERF re-ink ($_lines lines, $onScreen on screen): worst frame '
        '${worst.toStringAsFixed(2)} ms, p90 ${p90.toStringAsFixed(2)} ms, '
        'lines=${builds.of('_Line')} strokes=${builds.of('InkStroke')} '
        'badges=${builds.of('MemberBadge')} '
        'builds=${builds.total}\n  top: ${builds.top()}');

    // No line rebuilds: the merge reaches its marks through the scope.
    expect(builds.of('_Line'), 0);
    // The marks under the scope rebuild when the merge starts and when it
    // ends, never per frame (two strokes a line, twice); the covered
    // badges repaint, never rebuild.
    expect(builds.of('InkStroke'), lessThanOrEqualTo(onScreen * 2 * 2 + 8));
    expect(builds.of('MemberBadge'), lessThanOrEqualTo(onScreen * 2 + 4));
    expect(builds.of('Text'), lessThan(onScreen * 4),
        reason: 'no letters are laid out per frame');
    expect(p90, lessThan(16 * slowMachine));
    expect(worst, lessThan(100 * slowMachine));

    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse,
        reason: 'after the settle nothing runs: zero cost at rest');
    expect(
        container
            .read(rippleLedgerProvider('g1'))
            .valueOrNull
            ?.seen[RippleFeature.lists],
        contains('hc:1'));
    expect(tester.takeException(), isNull);
  });
}
