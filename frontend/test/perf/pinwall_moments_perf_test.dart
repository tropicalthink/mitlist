// Plan 072 law 7 gates for the pinwall's moments: a housemate's note or
// move arriving, and a note let go of, on a board of 200 notes. Only the
// note with the moment is built again; nothing runs once it has landed.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/moments/pieces/settle_move.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/pinwall/pinwall_moments_test.dart'
    show Board, board, note, meId, samId, recordHaptics;
import 'perf_probe.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    recordHaptics();
  });

  const wide = Size(1200, 900);
  final notes = [
    for (var i = 0; i < 200; i++)
      note('00000000-0000-0000-0000-${i.toString().padLeft(12, '0')}',
          i.isEven ? meId : samId, 'Note $i',
          x: 100.0 + (i % 14) * 210, y: 420.0 + (i ~/ 14) * 130),
  ];

  /// Pumps 16 ms frames until nothing is scheduled; answers the frame count
  /// and the slowest frame's build, layout and paint in microseconds.
  Future<({int frames, int worstUs})> toRest(WidgetTester tester) async {
    var frames = 0;
    var worst = 0;
    while (tester.binding.hasScheduledFrame && frames < 400) {
      final watch = Stopwatch()..start();
      await tester.pump(const Duration(milliseconds: 16));
      watch.stop();
      if (watch.elapsedMicroseconds > worst) worst = watch.elapsedMicroseconds;
      frames++;
    }
    return (frames: frames, worstUs: worst);
  }

  Future<Board> open(WidgetTester tester, List<PinwallPost> all) async {
    final b = await board(tester);
    await b.open(tester, first: notes, all: all, size: wide);
    // Past the opening pin-in and the pan hint.
    await tester.pump(const Duration(seconds: 5));
    return b;
  }

  testWidgets("200 notes: a housemate's note arriving builds one card",
      (tester) async {
    final theirs = note(
        '99999999-9999-9999-9999-999999999999', samId, 'Plumber comes at ten');
    final b = await open(tester, [...notes, theirs]);
    final builds = BuildCounter()..start();
    final watch = Stopwatch()..start();
    await b.live(tester, [theirs, ...notes]);
    final first = watch.elapsedMicroseconds;
    final rest = await toRest(tester);
    builds.stop();
    // ignore: avoid_print
    print(
        'PERF pinwall arrival (200 notes): cards=${builds.of('PinwallNoteCard')} '
        'builds=${builds.total} landing frames=${rest.frames} '
        'first frames=${first}us worst frame=${rest.worstUs}us');
    expect(builds.of('PinwallNoteCard'), 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets("200 notes: a housemate's move glides without building cards",
      (tester) async {
    final b = await open(tester, notes);
    final moved = notes[7];
    b.repo.moves.add((groupId: moved.groupId, postId: moved.id, userId: samId));
    await tester.pump();
    final builds = BuildCounter()..start();
    await b.live(tester, [
      for (final p in notes)
        p.id == moved.id
            ? note(p.id, p.userId, p.content, x: 1500, y: 1500)
            : p,
    ]);
    final rest = await toRest(tester);
    builds.stop();
    // ignore: avoid_print
    print(
        'PERF pinwall move (200 notes): cards=${builds.of('PinwallNoteCard')} '
        'builds=${builds.total} glide frames=${rest.frames} '
        'worst frame=${rest.worstUs}us');
    // The moved note's face takes its mover's ink once; the glide is paint.
    expect(builds.of('PinwallNoteCard'), lessThanOrEqualTo(1));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('200 notes: a note let go of builds only its own card',
      (tester) async {
    final b = await open(tester, notes);
    final target = find.text('Note 21');
    final pan = tester.widget<GestureDetector>(find
        .ancestor(
            of: target,
            matching: find.byWidgetPredicate(
                (w) => w is GestureDetector && w.onPanUpdate != null))
        .first);
    final builds = BuildCounter()..start();
    pan.onPanStart!(DragStartDetails());
    await tester.pump(const Duration(milliseconds: 16));
    for (var i = 0; i < 20; i++) {
      pan.onPanUpdate!(DragUpdateDetails(
          globalPosition: Offset.zero, delta: const Offset(6, 4)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    pan.onPanEnd!(DragEndDetails());
    final rest = await toRest(tester);
    builds.stop();
    // ignore: avoid_print
    print(
        'PERF pinwall drop (200 notes): cards=${builds.of('PinwallNoteCard')} '
        'builds=${builds.total} settle frames=${rest.frames} '
        'worst frame=${rest.worstUs}us saves=${b.repo.saved.length}');
    expect(builds.of('PinwallNoteCard'), 1);
    expect(b.repo.saved, hasLength(1));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('200 notes: a burst of 20 arriving lands without motion',
      (tester) async {
    final burst = [
      for (var i = 0; i < 20; i++)
        note('88888888-8888-8888-8888-${i.toString().padLeft(12, '0')}', samId,
            'Burst $i'),
    ];
    final b = await open(tester, [...notes, ...burst]);
    final builds = BuildCounter()..start();
    await b.live(tester, [...burst, ...notes]);
    final rest = await toRest(tester);
    builds.stop();
    // ignore: avoid_print
    print('PERF pinwall burst of 20 (200 notes): '
        'cards=${builds.of('PinwallNoteCard')} '
        'settles=${builds.of('SettleMove')} frames=${rest.frames} '
        'worst frame=${rest.worstUs}us');
    expect(find.byType(SettleMove), findsNothing);
    expect(builds.of('PinwallNoteCard'), 20);
    await tester.pump(const Duration(seconds: 5));
  });
}
