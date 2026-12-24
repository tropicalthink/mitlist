import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';

import '../../models/pinwall_models.dart';
import '../../utils/note_seed.dart';
import 'pinwall_board_layout.dart';

/// Writes a note's new place on the board (offline first); throws when it
/// could not be kept.
typedef PersistNotePosition = Future<void> Function(
    String postId, double x, double y);

/// What a live sync brought (plan 072), for the screen's moments.
@immutable
class BoardLiveChange {
  const BoardLiveChange({this.added = const [], this.moved = const {}});

  /// Notes new to the board, as they came. A note pinned here that comes
  /// back under its server id once its create synced is not new.
  final List<PinwallPost> added;

  /// Notes another phone put somewhere else: where each was.
  final Map<String, Offset> moved;

  static const BoardLiveChange none = BoardLiveChange();
}

/// The board's notes and where each sits: seeding from the snapshot the board
/// opened with, laying out notes that arrive live, dragging and dropping, and
/// saving a moved note (put back where it was when the save fails). The
/// screen keeps the camera and the animations; this is the state they draw.
class PinwallBoardController extends ChangeNotifier {
  PinwallBoardController({
    required List<PinwallPost> posts,
    required this.persistPosition,
  }) : _posts = List.of(posts);

  /// The pinned summary cards are draggable too, under these ids; their
  /// places are this viewer's own and never saved.
  static const String statsId = '__stats__';
  static const String tonightId = '__tonight__';

  final PersistNotePosition persistPosition;

  /// Told when a moved note could not be saved and went back.
  VoidCallback? onMoveFailed;

  /// The id a note has now: a note pinned on this phone gets its server id
  /// once its create synced (the repository's `resolveId`).
  String Function(String id)? resolveId;

  List<PinwallPost> _posts;
  List<PinwallPost> get posts => _posts;

  final Map<String, Offset> positions = {};
  final Map<String, Offset> _persistedPositions = {};
  final Map<String, int> _positionGenerations = {};

  Offset _statsPos = const Offset(BoardLayout.margin, BoardLayout.margin);
  Offset get statsPos => _statsPos;
  Offset _tonightPos = const Offset(
      BoardLayout.margin + BoardLayout.summaryStatsW + BoardLayout.summaryGap,
      BoardLayout.margin);
  Offset get tonightPos => _tonightPos;

  /// Notes that arrived live (after the first paint): they pin on one by one.
  final Set<String> enteringIds = {};

  final Map<String, int> _order = {};

  /// A note's place in the order it reached the board, which picks its pin's
  /// colour: it never changes while the board is open, so a note arriving
  /// at the top neither recolours nor rebuilds every other note.
  int orderOf(String id) => _order[id] ??= _order.length;

  final Map<String, String> _keys = {};

  /// The id a note reached the board with. It stays the same when the note
  /// gets its server id, so its widget does too: a note in the person's hand
  /// then is not dropped.
  String keyOf(String id) => _keys[id] ?? id;

  /// The item being dragged, lifted and raised to the front so it cannot
  /// slide under its neighbours.
  String? _activeId;
  String? get activeId => _activeId;

  bool _seeded = false;
  bool _disposed = false;

  /// How much the note cards are enlarged so their text stays readable at the
  /// viewer's text size. 1.0 is the size the board was designed at.
  double _cardScale = BoardLayout.cardScaleMin;

  /// A medium note's footprint at the current text size. Everything that lays
  /// out, clamps or measures a card goes through these.
  double get cardW => BoardLayout.cardW * _cardScale;
  double get cardH => BoardLayout.cardH * _cardScale;

  /// Seeds every note's place the first time (the footprint depends on the
  /// text size, only known once the screen has a context), then follows text
  /// size changes: bigger cards reach further, so a card at the cork's edge
  /// comes back inside it. Placement itself is untouched. No notification:
  /// the screen is rebuilding already.
  void applyTextScale(double textScale) {
    final scale =
        textScale.clamp(BoardLayout.cardScaleMin, BoardLayout.cardScaleMax);
    if (!_seeded) {
      _seeded = true;
      _cardScale = scale;
      for (final post in _posts) {
        orderOf(post.id);
        final saved = _savedPosition(post);
        if (saved != null) positions[post.id] = saved;
      }
      _persistedPositions.addAll(positions);
      _placeInFreeSlots([
        for (final post in _posts)
          if (!positions.containsKey(post.id)) post
      ]);
    } else if (scale != _cardScale) {
      _cardScale = scale;
      for (final id in positions.keys.toList()) {
        positions[id] = clamp(positions[id]!, noteWidthById(id), cardH);
      }
      for (final id in _persistedPositions.keys.toList()) {
        _persistedPositions[id] =
            clamp(_persistedPositions[id]!, noteWidthById(id), cardH);
      }
    }
  }

  /// Reconcile the board with the live post list: keep existing card
  /// positions, drop notes that were removed, and lay out newly-arrived ones
  /// on the next free grid slot so they pin on in place. Answers what came
  /// new and what another phone moved, for the screen's moments.
  BoardLiveChange syncPosts(List<PinwallPost> incoming) {
    if (_disposed) return BoardLiveChange.none;
    final incomingIds = {for (final p in incoming) p.id};
    // A note pinned here comes back under its server id once its create
    // synced: the same note, where it was, not a new one pinning on again.
    final adopted = <String, String>{};
    final resolve = resolveId;
    if (resolve != null) {
      for (final id in positions.keys) {
        if (incomingIds.contains(id)) continue;
        final now = resolve(id);
        if (now != id &&
            incomingIds.contains(now) &&
            !positions.containsKey(now)) {
          adopted[now] = id;
        }
      }
    }
    final added = <String>[];
    final addedPosts = <PinwallPost>[];
    final moved = <String, Offset>{};
    final unplaced = <PinwallPost>[];
    for (final p in incoming) {
      final was = adopted[p.id];
      if (was != null) {
        positions[p.id] = positions[was]!;
        _persistedPositions[p.id] = _persistedPositions[was] ?? positions[was]!;
        final generation = _positionGenerations[was];
        if (generation != null) _positionGenerations[p.id] = generation;
        _keys[p.id] = keyOf(was);
        if (_activeId == was) _activeId = p.id;
        if (_nudgedId == was) _nudgedId = p.id;
        final order = _order[was];
        if (order != null) _order[p.id] = order;
        continue;
      }
      if (!positions.containsKey(p.id)) {
        final saved = _savedPosition(p);
        if (saved != null) {
          positions[p.id] = _persistedPositions[p.id] = saved;
        } else {
          unplaced.add(p);
        }
        added.add(p.id);
        addedPosts.add(p);
      } else if (p.id != _activeId &&
          p.id != _nudgedId &&
          p.posX != null &&
          p.posY != null) {
        // Adopt a placement made on another device (or the server's confirmed
        // value), but never yank a card the user is actively dragging.
        final confirmed = clamp(Offset(p.posX!, p.posY!), noteWidth(p), cardH);
        final before = positions[p.id]!;
        if ((confirmed - before).distance > 1) moved[p.id] = before;
        positions[p.id] = confirmed;
        _persistedPositions[p.id] = confirmed;
      }
    }
    positions.removeWhere((id, _) => !incomingIds.contains(id));
    // Only once every other note is where it is now.
    _placeInFreeSlots(unplaced);
    _persistedPositions.removeWhere((id, _) => !incomingIds.contains(id));
    _positionGenerations.removeWhere((id, _) => !incomingIds.contains(id));

    // The stream only emits on real cache writes, so always adopt the new list.
    _posts = incoming;
    enteringIds
      ..removeWhere((id) => !incomingIds.contains(id))
      ..addAll(added);
    notifyListeners();
    return BoardLiveChange(added: addedPosts, moved: moved);
  }

  /// A note's rendered width on the board, which follows its chosen size and
  /// the viewer's text size. Used for the card itself, for clamping so a large
  /// note can't hang off the cork's edge, and for the opening camera fit.
  double noteWidth(PinwallPost post) {
    final base = switch (post.size) {
      'small' => 150.0,
      'large' => 250.0,
      _ => BoardLayout.cardW,
    };
    return base * _cardScale;
  }

  double noteWidthById(String id) {
    final post = _posts.firstWhereOrNull((p) => p.id == id);
    return post == null ? cardW : noteWidth(post);
  }

  /// Where someone put the note, or null when it was never moved.
  Offset? _savedPosition(PinwallPost post) {
    final px = post.posX;
    final py = post.posY;
    if (px == null || py == null) return null;
    return clamp(Offset(px, py), noteWidth(post), cardH);
  }

  /// Oldest first, so a new note never sends the others to other places the
  /// next time the board opens, here or on a housemate's screen.
  void _placeInFreeSlots(List<PinwallPost> posts) {
    posts.sort((a, b) {
      final byAge = a.createdAt.compareTo(b.createdAt);
      return byAge != 0 ? byAge : a.id.compareTo(b.id);
    });
    for (final post in posts) {
      positions[post.id] = _persistedPositions[post.id] = _freeSlot(post);
    }
  }

  /// The first grid slot no other note lies on, for a note nobody has moved.
  Offset _freeSlot(PinwallPost post) {
    final seed = noteSeed(post.id);
    final width = noteWidth(post);
    // Neighbouring slots may touch by the jitter; more than that is a pile.
    final touch = 40.0 * _cardScale;
    for (var index = 0; index < _gridSlots; index++) {
      final spot = _gridPosition(index, seed);
      final covered = positions.entries.any((other) {
        final dx = other.value.dx - spot.dx;
        final dy = (other.value.dy - spot.dy).abs();
        final reach = dx < 0 ? noteWidthById(other.key) : width;
        return dx.abs() < reach - touch && dy < cardH - touch;
      });
      if (!covered) return spot;
    }
    return _gridPosition(positions.length % _gridSlots, seed);
  }

  /// Rows of four down to the cork's lower edge.
  int get _gridSlots => math.max(
      1,
      4 *
          ((BoardLayout.boardH -
                  BoardLayout.margin -
                  BoardLayout.summaryBandH) ~/
              (cardH + 50.0)));

  Offset _gridPosition(int index, int idHash) {
    const cols = 4;
    final col = index % cols;
    final row = index ~/ cols;

    final baseX = BoardLayout.margin + col * (cardW + 60.0);
    final baseY =
        BoardLayout.margin + BoardLayout.summaryBandH + row * (cardH + 50.0);

    final h = idHash.abs();
    final jx = ((h % 80) - 40).toDouble();
    final jy = (((h >> 8) % 60) - 30).toDouble();

    return clamp(Offset(baseX + jx, baseY + jy), cardW, cardH);
  }

  /// Keep a card's top-left inside the cork so a note can never be dragged
  /// off the board and lost. The camera still roams free; the cards do not.
  Offset clamp(Offset o, double w, double h) {
    const inset = 16.0;
    final maxX = BoardLayout.boardW - w - inset;
    final maxY = BoardLayout.boardH - h - inset;
    return Offset(
      o.dx.clamp(inset, maxX < inset ? inset : maxX),
      o.dy.clamp(inset, maxY < inset ? inset : maxY),
    );
  }

  /// Where to point the camera when the cluster is too wide to frame at a
  /// readable zoom: the centre of the most recently pinned note. Null on an
  /// empty board.
  Offset? newestNoteCentre() {
    PinwallPost? newest;
    for (final p in _posts) {
      if (!positions.containsKey(p.id)) continue;
      if (newest == null || p.createdAt.isAfter(newest.createdAt)) newest = p;
    }
    if (newest == null) return null;
    final pos = positions[newest.id]!;
    return Offset(pos.dx + noteWidth(newest) / 2, pos.dy + cardH / 2);
  }

  // Inside InteractiveViewer's transform, drag deltas are already reported in
  // canvas-local space, so they are added directly (no scale division).
  void onNoteDrag(String postId, DragUpdateDetails details) {
    final cur = positions[postId] ?? Offset.zero;
    positions[postId] =
        clamp(cur + details.delta, noteWidthById(postId), cardH);
    notifyListeners();
  }

  void onStatsDrag(DragUpdateDetails details) {
    _statsPos = clamp(_statsPos + details.delta, BoardLayout.summaryStatsW,
        BoardLayout.summaryBandH);
    notifyListeners();
  }

  void onTonightDrag(DragUpdateDetails details) {
    _tonightPos = clamp(_tonightPos + details.delta,
        BoardLayout.summaryTonightW, BoardLayout.summaryBandH);
    notifyListeners();
  }

  /// The press a lift answers with (the moment director's touch).
  VoidCallback? onTouch;

  void lift(String id) {
    onTouch?.call();
    _activeId = id;
    notifyListeners();
  }

  void drop() {
    final id = _activeId;
    if (id == null) return;
    _activeId = null;
    notifyListeners();
    // The pinned summary cards are per-viewer scratch positions and stay
    // local; only real notes persist and sync to the household.
    if (id == statsId || id == tonightId) return;
    final pos = positions[id];
    if (pos != null) {
      final previous = _persistedPositions[id] ?? pos;
      unawaited(_persist(id, pos, previous));
    }
  }

  /// The note arrow keys or a screen reader are moving, and when it is saved:
  /// once, after the last step.
  String? _nudgedId;
  Timer? _nudgeTimer;
  static const Duration _nudgeSaveDelay = Duration(milliseconds: 700);

  /// Moves [id] without dragging it. Answers whether it had room to move.
  bool nudge(String id, Offset by) {
    if (_nudgedId != id) saveNudge();
    final from = positions[id];
    if (from == null) return false;
    final to = clamp(from + by, noteWidthById(id), cardH);
    if (to == from) return false;
    positions[id] = to;
    _nudgedId = id;
    _nudgeTimer?.cancel();
    _nudgeTimer = Timer(_nudgeSaveDelay, saveNudge);
    notifyListeners();
    return true;
  }

  /// Saves where the last nudged note stands now, if that is still owed.
  void saveNudge() {
    _nudgeTimer?.cancel();
    final id = _nudgedId;
    _nudgedId = null;
    final pos = positions[id];
    if (id == null || pos == null) return;
    unawaited(_persist(id, pos, _persistedPositions[id] ?? pos));
  }

  Future<void> _persist(String postId, Offset pos, Offset previous) async {
    final generation = (_positionGenerations[postId] ?? 0) + 1;
    _positionGenerations[postId] = generation;
    try {
      await persistPosition(postId, pos.dx, pos.dy);
      if (!_disposed && _positionGenerations[postId] == generation) {
        _persistedPositions[postId] = pos;
      }
    } catch (_) {
      if (_disposed || _positionGenerations[postId] != generation) return;
      positions[postId] = previous;
      _persistedPositions[postId] = previous;
      notifyListeners();
      onMoveFailed?.call();
    }
  }

  @override
  void dispose() {
    _nudgeTimer?.cancel();
    _disposed = true;
    super.dispose();
  }
}
