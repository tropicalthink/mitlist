import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/screens/pinwall/pinwall_board_controller.dart';

PinwallPost _post(String id, {double? x, double? y, int day = 1}) =>
    PinwallPost.fromJson({
      'id': id,
      'group_id': 'g1',
      'user_id': 'u1',
      'content': 'note $id',
      'created_at': '2026-12-${day.toString().padLeft(2, '0')}T10:00:00Z',
      'updated_at': '2026-12-01T10:00:00Z',
      if (x != null) 'pos_x': x,
      if (y != null) 'pos_y': y,
    });

DragUpdateDetails _by(Offset d) =>
    DragUpdateDetails(globalPosition: Offset.zero, delta: d);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a dropped note is saved where it was put', () async {
    final saved = <(String, double, double)>[];
    final c = PinwallBoardController(
      posts: [_post('a', x: 400, y: 500)],
      persistPosition: (id, x, y) async => saved.add((id, x, y)),
    )..applyTextScale(1.0);
    c.lift('a');
    c.onNoteDrag('a', _by(const Offset(30, -20)));
    c.drop();
    await Future<void>.delayed(Duration.zero);
    expect(saved, [('a', 430.0, 480.0)]);
    expect(c.activeId, isNull);
  });

  test('a move that cannot be saved goes back and says so', () async {
    var told = 0;
    final c = PinwallBoardController(
      posts: [_post('a', x: 400, y: 500)],
      persistPosition: (id, x, y) async => throw StateError('offline'),
    )
      ..applyTextScale(1.0)
      ..onMoveFailed = () => told++;
    c.lift('a');
    c.onNoteDrag('a', _by(const Offset(100, 100)));
    c.drop();
    await Future<void>.delayed(Duration.zero);
    expect(c.positions['a'], const Offset(400, 500));
    expect(told, 1);
  });

  test('the summary cards move but are never saved', () async {
    var saves = 0;
    final c = PinwallBoardController(
      posts: const [],
      persistPosition: (id, x, y) async => saves++,
    )..applyTextScale(1.0);
    final before = c.statsPos;
    c.lift(PinwallBoardController.statsId);
    c.onStatsDrag(_by(const Offset(10, 10)));
    c.drop();
    await Future<void>.delayed(Duration.zero);
    expect(c.statsPos, before + const Offset(10, 10));
    expect(saves, 0);
  });

  test('live notes keep places, adopt other devices and drop removed ones', () {
    final c = PinwallBoardController(
      posts: [_post('a', x: 400, y: 500), _post('b')],
      persistPosition: (id, x, y) async {},
    )..applyTextScale(1.0);
    final bPlace = c.positions['b'];
    c.syncPosts([_post('a', x: 600, y: 700), _post('c')]);
    expect(c.positions['a'], const Offset(600, 700));
    expect(c.positions.containsKey('b'), isFalse);
    expect(c.positions.containsKey('c'), isTrue);
    expect(c.enteringIds, {'c'});
    expect(bPlace, isNotNull);
  });

  test('a new note takes a free place and leaves the others where they are',
      () {
    PinwallBoardController board(List<PinwallPost> posts) =>
        PinwallBoardController(
          posts: posts,
          persistPosition: (id, x, y) async {},
        )..applyTextScale(1.0);
    final a = _post('a', day: 1);
    final b = _post('b', day: 2);
    final first = board([b, a]);
    // Someone dragged "a" to where the third note would go.
    final third = board([_post('c', day: 3), b, a]).positions['c']!;
    final moved = _post('a', x: third.dx, y: third.dy, day: 1);

    // Live, and the next time the board opens: newest first in the list.
    final c = _post('c', day: 3);
    first.syncPosts([c, b, moved]);
    final reopened = board([c, b, moved]);
    for (final shown in [first, reopened]) {
      final gap = shown.positions['c']! - third;
      expect(gap.dx.abs() > 130 || gap.dy.abs() > 190, isTrue,
          reason: 'not on top of "a"');
    }
    expect(board([b, a]).positions, board([c, b, a]).positions..remove('c'),
        reason: 'a new note moves nobody');
  });

  test('a note is never left off the cork', () {
    final c = PinwallBoardController(
      posts: [_post('a', x: 99999, y: -50)],
      persistPosition: (id, x, y) async {},
    )..applyTextScale(1.0);
    final p = c.positions['a']!;
    expect(p.dy, 16);
    expect(p.dx, lessThan(3200 - c.cardW));
  });
}
