import 'dart:async';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../moments/ink.dart';
import '../../moments/moment.dart';
import '../../moments/moment_director.dart';
import '../../moments/pieces/ink_arrival.dart';
import '../../moments/pieces/settle_move.dart';
import '../../models/auth_models.dart';
import '../../models/group_models.dart';
import '../../models/pinwall_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/group_provider.dart';
import '../../providers/list_provider.dart';
import '../../providers/pinwall_provider.dart';
import '../../providers/presence_provider.dart' show boardMembersProvider;
import '../../repositories/pinwall_repository.dart' show PinwallNoteMove;
import '../../theme/animations.dart';
import '../../theme/colors.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../l10n/app_localizations.dart';
import '../../router.dart' show currentGroupIdProvider;
import '../../services/group_id_validator.dart';
import '../../utils/active_group_context.dart';
import '../../sheets/pinwall_note_editor_sheet.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/pinwall/pinwall_composer.dart';
import '../../widgets/pinwall/pinwall_note_card.dart';
import 'pinwall_board_controller.dart';
import 'pinwall_board_layout.dart';
import 'pinwall_board_canvas.dart';
import 'pinwall_board_keepsake.dart';
import 'pinwall_board_presence.dart';
import 'pinwall_board_summary.dart';
import 'pinwall_board_controls.dart';

// ─── Entry point ─────────────────────────────────────────────────────────────

/// A note's moment this visit (plan 072): whose ink its pin is in, the words
/// at its foot, and how it came to be where it is.
@immutable
class _NoteMark {
  const _NoteMark({
    required this.gen,
    this.by,
    this.words,
    this.drop = false,
    this.glide,
    this.own = false,
  });

  /// Each new mark on a note plays afresh.
  final int gen;

  /// Whose ink the pin is in; null keeps its own colour.
  final String? by;

  /// Said at the note's foot for a moment (and to a screen reader).
  final String? words;

  /// Set down from a little above (pinned now).
  final bool drop;

  /// Moved by another phone: where it was, from where it is now.
  final Offset? glide;

  /// The person's own: its landing plays the haptic.
  final bool own;
}

class PinwallBoardScreen extends ConsumerStatefulWidget {
  const PinwallBoardScreen({
    super.key,
    required this.groupId,
    required this.me,
    required this.posts,
    this.focusPostId,
  });

  final String groupId;
  final User? me;
  final List<PinwallPost> posts;

  /// A note to bring into view on opening: the one a reminder was about.
  final String? focusPostId;

  /// The board as the `pinwallBoard` route (`/home/pinwall?note=<id>`),
  /// which a note's reminder (the notification, the calendar) opens. It
  /// floats over Home like the board Home's "All notes" opens.
  static Page<void> page({LocalKey? key, String? focusPostId}) {
    return CustomTransitionPage<void>(
      key: key,
      opaque: false,
      barrierColor: Colors.transparent,
      transitionDuration: BoardLayout.zoomDuration,
      reverseTransitionDuration: BoardLayout.zoomDuration,
      child: _PinwallBoardRoute(focusPostId: focusPostId),
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          FadeTransition(opacity: animation, child: child),
    );
  }

  static Future<void> show(
    BuildContext context, {
    required String groupId,
    required User? me,
    required List<PinwallPost> posts,
  }) {
    return Navigator.of(context).push<void>(
      PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: BoardLayout.zoomDuration,
        reverseTransitionDuration: BoardLayout.zoomDuration,
        pageBuilder: (ctx, animation, secondaryAnimation) =>
            PinwallBoardScreen(groupId: groupId, me: me, posts: posts),
        transitionsBuilder: (ctx, animation, secondaryAnimation, child) =>
            child,
      ),
    );
  }

  @override
  ConsumerState<PinwallBoardScreen> createState() => _PinwallBoardScreenState();
}

class _PinwallBoardScreenState extends ConsumerState<PinwallBoardScreen>
    with TickerProviderStateMixin {
  final TransformationController _transformCtrl = TransformationController();

  /// The notes and where each sits (seeded from the snapshot handed in at
  /// open time, then kept in sync with the realtime stream).
  late final PinwallBoardController _board;
  late final AnimationController _staggerCtrl;
  // Staggered entrance keyed by post id (stable across live reordering).
  late final Map<String, Animation<double>> _initialEntranceById;
  final List<CurvedAnimation> _ownedCurves = [];
  // Entrance for the pinned summary memos — first beat of the stagger.
  late final CurvedAnimation _summaryAnim;
  bool _didSetInitialTransform = false;

  // Shown briefly on first open to hint at pan/zoom
  bool _showHint = true;

  /// Notes with a moment this visit (plan 072).
  final Map<String, _NoteMark> _marks = {};
  int _markGen = 0;

  /// Who moved which note, as the stream said, until the refetch brings the
  /// new place.
  final Map<String, ({String userId, DateTime at})> _movers = {};
  StreamSubscription<PinwallNoteMove>? _moveSub;
  late final PinwallBoardsOpen _boardsOpen;

  /// Whether the notes were known when the board opened; when not, the
  /// first list that arrives is what was already there, not news.
  late bool _baselineOwed;

  /// The note to bring into view, until it has been.
  late String? _pendingFocus = widget.focusPostId;
  final GlobalKey _focusKey = GlobalKey(debugLabel: 'pinwall-focus-note');

  /// The note a reminder opened the board on wears a soft accent wash for a
  /// moment once it is in view, so the eye lands on it (as a list line a
  /// search jumped to does).
  String? _washId;
  Timer? _washTimer;
  static const Duration _washHold = Duration(milliseconds: 1200);

  void _washFocused(String id) {
    _washTimer?.cancel();
    setState(() => _washId = id);
    _washTimer = Timer(_washHold, () {
      if (mounted) setState(() => _washId = null);
    });
  }

  @override
  void initState() {
    super.initState();
    _boardsOpen = ref.read(pinwallBoardsOpenProvider)..count += 1;
    _baselineOwed =
        !ref.read(pinwallPostsByGroupProvider(widget.groupId)).hasValue;
    _board = PinwallBoardController(
      posts: widget.posts,
      persistPosition: _persistPosition,
    )
      ..onMoveFailed = _moveFailed
      ..onTouch = (() {
        if (mounted) MomentDirector.of(context).touch();
      })
      ..addListener(_onBoardChanged);

    // The whole pin-in, however many notes, fits in [BoardLayout.pinInDuration]: a
    // per-note step made a full board wait over a second.
    _staggerCtrl =
        AnimationController(vsync: this, duration: BoardLayout.pinInDuration);

    _initialEntranceById = {
      for (var i = 0; i < widget.posts.length; i++)
        widget.posts[i].id: _ownedCurve(
          (i * 0.07).clamp(0.0, 0.6),
          ((i * 0.07) + 0.4).clamp(0.0, 1.0),
        ),
    };

    _summaryAnim = CurvedAnimation(
      parent: _staggerCtrl,
      curve: const Interval(0.0, 0.4, curve: Curves.easeOutCubic),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final disableAnim = MediaQuery.of(context).disableAnimations;
      if (disableAnim) {
        _staggerCtrl.value = 1.0;
      } else {
        // Pin the notes while the board zooms in, not after it.
        _staggerCtrl.forward();
      }

      // Hide hint after 3s
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) setState(() => _showHint = false);
      });

      // Open the realtime stream so a flatmate's note appears as it's pinned.
      // Idempotent and owned by the hub section's lifecycle, so the board does
      // not detach on close (that would also silence the home hub).
      final repo = await ref.read(pinwallRepositoryProvider.future);
      if (!mounted) return;
      _board.resolveId = repo.resolveId;
      _moveSub = repo.noteMoves.listen((move) {
        if (move.groupId != widget.groupId) return;
        _movers[move.postId] = (userId: move.userId, at: clock.now());
      });
      repo.attachSse(ref.read(sseServiceProvider), widget.groupId);
    });
  }

  CurvedAnimation _ownedCurve(double start, double end) {
    final curve = CurvedAnimation(
      parent: _staggerCtrl,
      curve: Interval(start, end, curve: Curves.easeOutCubic),
    );
    _ownedCurves.add(curve);
    return curve;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _cardCache.clear();
    _itemCache.clear();

    // Cards grow with the viewer's text size (the app's own "Text size" setting
    // composes into the platform scaler, so this picks up both). A rebuild
    // always follows didChangeDependencies, so mutating state here needs no
    // setState.
    _board.applyTextScale(MediaQuery.textScalerOf(context).scale(1.0));

    if (!_didSetInitialTransform) {
      _didSetInitialTransform = true;
      _centerOnNotes();
    }
  }

  @override
  void deactivate() {
    // While the providers are still there to save it with.
    _board.saveNudge();
    super.deactivate();
  }

  @override
  void dispose() {
    _boardsOpen.count -= 1;
    unawaited(_moveSub?.cancel());
    _washTimer?.cancel();
    for (final c in _ownedCurves) {
      c.dispose();
    }
    _summaryAnim.dispose();
    _board
      ..removeListener(_onBoardChanged)
      ..dispose();
    _transformCtrl.dispose();
    _staggerCtrl.dispose();
    super.dispose();
  }

  /// Aim the camera when the board opens.
  ///
  /// The board used to fit the whole cluster to the viewport at any zoom down
  /// to 0.35, which on a phone with a spread-out cluster opened on unreadable
  /// note text. Now the fit never goes below [BoardLayout.minReadableScale]: if the
  /// cluster doesn't fit at that zoom we stop shrinking and point the camera at
  /// the newest note instead, so the board opens on something you can read and
  /// the rest is a pinch (or a pan) away — the InteractiveViewer still allows
  /// zooming all the way out to its `minScale`.
  void _centerOnNotes() {
    final size = MediaQuery.of(context).size;
    if (size.isEmpty) return;

    // Start from the pinned summary band so it's always in view, then expand
    // to include the notes cluster.
    double minX = BoardLayout.margin, minY = BoardLayout.margin;
    double maxX = BoardLayout.summaryRight,
        maxY = BoardLayout.margin + BoardLayout.summaryBandH;
    for (final entry in _board.positions.entries) {
      final p = entry.value;
      final w = _board.noteWidthById(entry.key);
      if (p.dx < minX) minX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dx + w > maxX) maxX = p.dx + w;
      if (p.dy + _board.cardH > maxY) maxY = p.dy + _board.cardH;
    }

    // An empty board frames its hint and the button that pins the first
    // note, under the summary band.
    if (_board.posts.isEmpty) {
      maxY =
          math.max(maxY, BoardLayout.margin + BoardLayout.summaryBandH + 240);
    }

    final clusterW = maxX - minX;
    final clusterH = maxY - minY;
    final fit = size.width / (clusterW + 80);
    final scale = fit.clamp(BoardLayout.minReadableScale, 1.0);

    // Fits at a readable zoom → frame the whole cluster. Otherwise centre on
    // the note most recently pinned, which is what the viewer came to see.
    final clusterCentre = Offset(minX + clusterW / 2, minY + clusterH / 2);
    final focus = fit >= BoardLayout.minReadableScale
        ? clusterCentre
        : (_board.newestNoteCentre() ?? clusterCentre);

    final tx = size.width / 2 - focus.dx * scale;
    final ty = size.height / 2 - focus.dy * scale;

    _transformCtrl.value = Matrix4.identity()
      ..translateByDouble(tx, ty, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  void _onBoardChanged() {
    if (mounted) setState(() {});
  }

  /// A mover the stream named lately enough to be this move's.
  static const Duration _moverFresh = Duration(seconds: 30);

  /// The live list changed: the board follows it, and what came with it plays
  /// as its moment (plan 072): a note pinned on this phone drops on with
  /// "Pinned.", a housemate's note drops on in their ink with their name, a
  /// note another phone moved glides there. Housemates' marks never buzz
  /// (D-84); more than a few at once land without motion.
  void _onLivePosts(List<PinwallPost> posts) {
    final change = _board.syncPosts(posts);
    if (_baselineOwed) {
      _baselineOwed = false;
      return;
    }
    if (!mounted) return;
    final me = widget.me?.id;
    final director = MomentDirector.of(context);
    final reduce = !MitlistAnimations.enabled(context);
    final l10n = AppLocalizations.of(context)!;
    final names = ref.read(pinwallAuthorNamesProvider(widget.groupId));

    final theirs = [
      for (final p in change.added)
        if (p.userId.isNotEmpty && p.userId != me) p,
    ];
    // A few land with their moment (with reduced motion, at once, the
    // words for a screen reader); more at once land plainly.
    final moving = director.arrivalsMove(theirs.length + change.moved.length);
    if (!moving) _board.enteringIds.removeAll([for (final p in theirs) p.id]);
    var changed = false;
    for (final p in change.added) {
      if (me != null && p.userId == me && p.id.startsWith('local-')) {
        // Pinned on this phone just now.
        final play = director.play(NotePinned(p.id), reduceMotion: reduce);
        _marks[p.id] = _NoteMark(
          gen: ++_markGen,
          by: me,
          words: play.words ? l10n.momentPinned : null,
          drop: true,
          own: true,
        );
        changed = true;
      } else if (theirs.contains(p)) {
        director.play(HousematePinned(p.id, p.userId), reduceMotion: reduce);
        if (!moving) continue;
        final name = names[p.userId];
        _marks[p.id] = _NoteMark(
          gen: ++_markGen,
          by: p.userId,
          words: name == null ? null : l10n.momentPinnedBy(name),
          drop: true,
        );
        changed = true;
      }
    }
    final now = clock.now();
    _movers.removeWhere((_, m) => now.difference(m.at) > _moverFresh);
    for (final entry in change.moved.entries) {
      final id = entry.key;
      final mover = _movers.remove(id)?.userId;
      if (mover != null && mover != me) {
        director.play(HousemateMovedNote(id, mover), reduceMotion: reduce);
      }
      if (!moving) continue;
      final to = _board.positions[id];
      if (to == null) continue;
      final name = mover == null || mover == me ? null : names[mover];
      _marks[id] = _NoteMark(
        gen: ++_markGen,
        by: mover ?? _marks[id]?.by,
        words: name == null ? null : l10n.momentMovedBy(name),
        glide: entry.value - to,
      );
      changed = true;
    }
    if (changed) setState(() {});
  }

  /// The person let go of a note: it settles where they put it, its pin in
  /// their ink (plan 072). Its place is saved now, once, never while it was
  /// dragged; the haptic plays as it comes to rest ([_settled]).
  void _drop() {
    final id = _board.activeId;
    _board.drop();
    if (id == null ||
        id == PinwallBoardController.statsId ||
        id == PinwallBoardController.tonightId) {
      return;
    }
    MomentDirector.of(context).play(
      NoteMoved(id),
      reduceMotion: !MitlistAnimations.enabled(context),
    );
    final me = widget.me?.id;
    if (me == null) return;
    setState(() => _marks[id] = _NoteMark(gen: ++_markGen, by: me));
  }

  /// A note the person put down, or pinned here, came to rest: the Done
  /// moment's contact frame.
  void _settled() {
    if (mounted) MomentDirector.of(context).contact();
  }

  /// [userId]'s ink on this board.
  Color _inkOf(String userId) {
    final theme = Theme.of(context);
    final roster = [
      for (final m
          in ref.read(boardMembersProvider(widget.groupId)).valueOrNull ??
              const <GroupMemberProfile>[])
        m.userId,
    ];
    return InkColor.of(
      userId,
      theme.brightness,
      roster: roster,
      surface: theme.colorScheme.surface,
    );
  }

  /// How far one arrow key, or one step of a screen reader's action, moves a
  /// note.
  static const double _nudgeStep = MitlistSpacing.space6;

  void _nudge(String id, Offset step) {
    if (_board.nudge(id, step * _nudgeStep)) _bringIntoView(id);
  }

  /// A note reached with Tab, or moved with the arrow keys, is on screen.
  void _bringIntoView(String id) {
    final pos = _board.positions[id];
    if (pos == null) return;
    final size = MediaQuery.sizeOf(context);
    final view = _transformCtrl.value;
    final scale = view.getMaxScaleOnAxis();
    final note = MatrixUtils.transformRect(
        view, pos & Size(_board.noteWidthById(id), _board.cardH));
    // Clear of the controls at the top.
    final room = Rect.fromLTRB(MitlistSpacing.md, MitlistSpacing.space16,
        size.width - MitlistSpacing.md, size.height - MitlistSpacing.md);
    if (room.contains(note.topLeft) && room.contains(note.bottomRight)) return;
    final centre = pos + Offset(_board.noteWidthById(id) / 2, _board.cardH / 2);
    _transformCtrl.value = Matrix4.identity()
      ..translateByDouble(size.width / 2 - centre.dx * scale,
          size.height / 2 - centre.dy * scale, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  /// The free board for the keyboard: Tab goes from note to note and brings
  /// each into view, the arrow keys move it.
  Widget _keyed(String id, Widget card) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              _nudge(id, const Offset(0, -1)),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              _nudge(id, const Offset(0, 1)),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              _nudge(id, const Offset(-1, 0)),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              _nudge(id, const Offset(1, 0)),
        },
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          includeSemantics: false,
          onFocusChange: (focused) {
            if (focused &&
                FocusManager.instance.highlightMode ==
                    FocusHighlightMode.traditional) {
              _bringIntoView(id);
            }
          },
          child: card,
        ),
      );

  Future<void> _persistPosition(String postId, double x, double y) async {
    final repo = await ref.read(pinwallRepositoryProvider.future);
    await repo.updatePostPositionOfflineFirst(widget.groupId, postId, x, y);
    // Hand the move to the sync session, the way creates and deletes do.
    // Nothing inside the write arms a sync, so without this the move would
    // sit in the outbox until connectivity flips or the app is resumed.
    repo.noteLocalWrite();
  }

  void _moveFailed() {
    if (!mounted) return;
    AppToast.error(
        context, AppLocalizations.of(context)!.pinwallCouldNotMoveNote);
  }

  /// Compose a note right from the board: a sheet hosts the same full
  /// composer as the hub (text, reminder, entity link, photos), and closes
  /// itself leaving the board open underneath.
  Future<void> _composeNote() async {
    MomentDirector.of(context).touch();
    await PinwallComposer.show(
      context,
      groupId: widget.groupId,
      me: widget.me,
    );
  }

  /// Each note's card as last built. Dragging a note rebuilds the board every
  /// frame; a card whose note, place in the order, width, moment and
  /// entrance are unchanged is handed back as the same widget, so only the
  /// moved note's position changes.
  final Map<
      String,
      ({
        PinwallPost post,
        int index,
        double width,
        _NoteMark? mark,
        bool live,
        Widget card,
      })> _cardCache = {};

  @override
  void didUpdateWidget(covariant PinwallBoardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _cardCache.clear();
    _itemCache.clear();
  }

  /// One note as the board shows it. A note that arrived live (after the
  /// first paint) pins on by itself; one with a moment (plan 072) plays it.
  Widget _noteCard(
    BuildContext context,
    PinwallPost post,
    int index, {
    required double width,
  }) {
    final isLive = _initialEntranceById[post.id] == null &&
        _board.enteringIds.contains(post.id);
    final mark = _marks[post.id];
    final cached = _cardCache[post.id];
    if (cached != null &&
        identical(cached.post, post) &&
        cached.index == index &&
        cached.width == width &&
        identical(cached.mark, mark) &&
        cached.live == isLive) {
      return cached.card;
    }
    final by = mark?.by;
    Widget card = _buildNoteCard(
      context,
      post,
      index,
      width: width,
      pinInk: by == null ? null : _inkOf(by),
    );
    if (mark != null && mark.drop) {
      card = BoardPinOnEntrance(
        key: ValueKey('pin-on-${mark.gen}'),
        onSettled: mark.own ? _settled : null,
        child: card,
      );
    } else if (mark?.glide case final glide?) {
      card = SettleMove(
        key: ValueKey('glide-${mark!.gen}'),
        grow: false,
        by: glide,
        child: card,
      );
    } else if (isLive) {
      card = BoardPinOnEntrance(child: card);
    }
    final words = mark?.words;
    if (mark != null && words != null && by != null) {
      card = InkArrival(
        key: ValueKey('words-${mark.gen}'),
        name: words,
        ink: _inkOf(by),
        show: true,
        announcement: words,
        alignment: AlignmentDirectional.bottomEnd,
        child: card,
      );
    }
    _cardCache[post.id] = (
      post: post,
      index: index,
      width: width,
      mark: mark,
      live: isLive,
      card: card,
    );
    return card;
  }

  Widget _buildNoteCard(
    BuildContext context,
    PinwallPost post,
    int index, {
    required double width,
    Color? pinInk,
  }) {
    return PinwallNoteCard(
      pinInk: pinInk,
      variant: PinwallNoteCardVariant.board,
      index: index,
      groupId: widget.groupId,
      me: widget.me,
      post: post,
      width: width,
      onOpenLinkedEntity: (ctx) => _openLinkedEntity(ctx, post),
      onMove: (step) => _nudge(post.id, step),
      onEdit: () {
        MomentDirector.of(context).touch();
        showPinwallNoteEditorSheet(
          context,
          groupId: widget.groupId,
          post: post,
        );
      },
    );
  }

  /// Brings [PinwallBoardScreen.focusPostId] into view once it is on the
  /// board (it may arrive with the live list after the first frame): the
  /// phone column scrolls to it, the free board centres on it.
  void _focusAfterFrame({required bool phone}) {
    final id = _pendingFocus;
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pendingFocus != id) return;
      if (phone) {
        final ctx = _focusKey.currentContext;
        if (ctx == null) return;
        _pendingFocus = null;
        unawaited(Scrollable.ensureVisible(ctx, alignment: 0.2));
        _washFocused(id);
        return;
      }
      final pos = _board.positions[id];
      final post = _board.posts.firstWhereOrNull((p) => p.id == id);
      if (pos == null || post == null) return;
      _pendingFocus = null;
      final size = MediaQuery.sizeOf(context);
      final scale = _transformCtrl.value
          .getMaxScaleOnAxis()
          .clamp(BoardLayout.minReadableScale, 1.0);
      final centre = Offset(
          pos.dx + _board.noteWidth(post) / 2, pos.dy + _board.cardH / 2);
      _transformCtrl.value = Matrix4.identity()
        ..translateByDouble(size.width / 2 - centre.dx * scale,
            size.height / 2 - centre.dy * scale, 0, 1)
        ..scaleByDouble(scale, scale, 1, 1);
    });
  }

  /// The phone layout: every note at full size in one column on the cork,
  /// newest first. Notes are read here, not arranged; arranging is the free
  /// board's job on a bigger screen.
  Widget _buildNoteColumn(BuildContext context, {required bool dark}) {
    final newestFirst = List<PinwallPost>.of(_board.posts)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final insets = MediaQuery.paddingOf(context);
    // Clear of the top controls and the add-note button (44 high each).
    const chrome = 44 + MitlistSpacing.md * 2;
    return ColoredBox(
      color: dark ? MitlistColors.pinwallBoardDark : MitlistColors.pinwallBoard,
      child: CustomPaint(
        painter: BoardCorkGrainPainter(dark: dark),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = math.min(
              constraints.maxWidth - MitlistSpacing.md * 2,
              BoardLayout.columnNoteMaxW,
            );
            return ListView(
              padding: EdgeInsets.fromLTRB(
                MitlistSpacing.md,
                insets.top + chrome,
                MitlistSpacing.md,
                insets.bottom + chrome,
              ),
              children: [
                // A household keepsake (plan 072), above the newest note.
                Padding(
                  padding: const EdgeInsets.only(bottom: MitlistSpacing.lg),
                  child: Center(
                    child: BoardKeepsake(groupId: widget.groupId, width: width),
                  ),
                ),
                if (_board.posts.isEmpty)
                  BoardEmptyHint(dark: dark, onAdd: _composeNote),
                for (var i = 0; i < newestFirst.length; i++)
                  Padding(
                    key: newestFirst[i].id == widget.focusPostId
                        ? _focusKey
                        // Not the id: that changes as a note pinned here syncs.
                        : ValueKey(_board.orderOf(newestFirst[i].id)),
                    padding: const EdgeInsets.only(bottom: MitlistSpacing.lg),
                    child: Center(
                      child: PinwallFocusWash(
                        on: _washId == newestFirst[i].id,
                        child: _noteCard(
                          context,
                          newestFirst[i],
                          _board.orderOf(newestFirst[i].id),
                          width: width,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Each cork item as last built, with what it was built from. A drag
  /// moves one item a frame; the others come back as the same widgets.
  final Map<
      String,
      ({
        Offset position,
        bool active,
        Animation<double>? entrance,
        Object child,
        Widget item,
      })> _itemCache = {};

  Widget _boardItem(
    String id, {
    required Offset position,
    required Animation<double>? entrance,
    required Object childKey,
    required Widget Function() child,
    required ValueChanged<DragUpdateDetails> onDrag,
  }) {
    final active = _board.activeId == id;
    final cached = _itemCache[id];
    if (cached != null &&
        cached.position == position &&
        cached.active == active &&
        identical(cached.entrance, entrance) &&
        cached.child == childKey) {
      return cached.item;
    }
    final note = id != PinwallBoardController.statsId &&
        id != PinwallBoardController.tonightId;
    final item = BoardDraggableItem(
      key: ValueKey(_board.keyOf(id)),
      position: position,
      isActive: active,
      entrance: entrance,
      onLift: () => _board.lift(id),
      onDrop: _drop,
      onDrag: onDrag,
      onSettled: note ? _settled : null,
      child: child(),
    );
    _itemCache[id] = (
      position: position,
      active: active,
      entrance: entrance,
      child: childKey,
      item: item,
    );
    return item;
  }

  /// All draggable cork items, sorted so the lifted card paints last.
  List<Widget> _buildBoardItems(BuildContext context, {required bool dark}) {
    final summaryKey = (widget.groupId, widget.me?.id, dark);
    final layers = <({String id, int order, Widget child})>[
      (
        id: PinwallBoardController.statsId,
        order: 0,
        child: _boardItem(
          PinwallBoardController.statsId,
          position: _board.statsPos,
          entrance: _summaryAnim,
          onDrag: _board.onStatsDrag,
          childKey: summaryKey,
          child: () => BoardStatsCard(
            groupId: widget.groupId,
            currentUserId: widget.me?.id,
            dark: dark,
          ),
        ),
      ),
      (
        id: PinwallBoardController.tonightId,
        order: 1,
        child: _boardItem(
          PinwallBoardController.tonightId,
          position: _board.tonightPos,
          entrance: _summaryAnim,
          onDrag: _board.onTonightDrag,
          childKey: summaryKey,
          child: () => BoardTonightTicket(groupId: widget.groupId, dark: dark),
        ),
      ),
      for (var i = 0; i < _board.posts.length; i++)
        () {
          final post = _board.posts[i];
          final id = post.id;
          // Initial batch keeps its staggered entrance (keyed by id so it
          // survives reordering); notes that arrive live pin on individually.
          final initial = _initialEntranceById[id];
          // Grow the card with the viewer's text size so bigger note text
          // gets a bigger sticky note instead of a tighter one. Matches the
          // width the board clamps and measures with.
          final card = _noteCard(context, post, _board.orderOf(post.id),
              width: _board.noteWidth(post));
          return (
            id: id,
            // Newest first in the list, so the newest is on top of the pile.
            order: 2 + _board.posts.length - i,
            child: _boardItem(
              id,
              position: _board.positions[id]!,
              entrance: initial,
              onDrag: (d) => _board.onNoteDrag(id, d),
              childKey: card,
              child: () => _keyed(id, card),
            ),
          );
        }(),
    ];

    layers.sort((a, b) {
      final aLifted = a.id == _board.activeId;
      final bLifted = b.id == _board.activeId;
      if (aLifted != bLifted) return aLifted ? 1 : -1;
      return a.order.compareTo(b.order);
    });

    return layers.map((l) => l.child).toList();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final boardBg =
        dark ? MitlistColors.pinwallBoardDark : MitlistColors.pinwallBoard;
    final boardBorder = dark
        ? MitlistColors.pinwallBoardBorderDark
        : MitlistColors.pinwallBoardBorder;

    // The free board means nothing to a screen reader: notes lie anywhere,
    // most of them off screen. It gets the phone's column, newest first.
    final phone = MediaQuery.sizeOf(context).shortestSide <
            BoardLayout.freeBoardMinShortestSide ||
        MediaQuery.accessibleNavigationOf(context);
    _focusAfterFrame(phone: phone);

    // Keep the board in sync with the realtime stream while it's open, so a
    // flatmate pinning or removing a note repaints here without a reopen.
    ref.listen<AsyncValue<List<PinwallPost>>>(
      pinwallPostsByGroupProvider(widget.groupId),
      (_, next) => next.whenData(_onLivePosts),
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            unawaited(Navigator.of(context).maybePop()),
      },
      child: Focus(
        autofocus: true,
        skipTraversal: true,
        includeSemantics: false,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Hero(
            tag: 'pinwall_board_${widget.groupId}',
            flightShuttleBuilder: (ctx, anim, dir, fromCtx, toCtx) {
              return AnimatedBuilder(
                animation: anim,
                builder: (_, __) => Container(
                  decoration: BoxDecoration(
                    color: boardBg,
                    borderRadius: BorderRadius.circular(
                      MitlistTheme.radiusLg * (1.0 - anim.value),
                    ),
                    border: Border.all(color: boardBorder, width: 2),
                  ),
                ),
              );
            },
            child: Stack(
              // Fill the screen even though every layer below is Positioned.fill,
              // so the board never collapses if the parent hands loose constraints.
              fit: StackFit.expand,
              children: [
                if (phone)
                  Positioned.fill(child: _buildNoteColumn(context, dark: dark))
                else ...[
                  // The wall the board hangs on — static behind the pannable cork, so
                  // panning/zooming reveals a framed board floating in space rather
                  // than an infinite sea of cork.
                  Positioned.fill(
                    child: CustomPaint(painter: BoardWallPainter(dark: dark)),
                  ),
                  // Board surface + notes (free pan/zoom over the static wall).
                  Positioned.fill(
                    child: InteractiveViewer(
                      transformationController: _transformCtrl,
                      minScale: 0.2,
                      maxScale: 2.0,
                      constrained: false,
                      // Free-pan a canvas larger than the viewport; without this the
                      // initial centered transform is clamped and snaps on first touch.
                      boundaryMargin: const EdgeInsets.all(double.infinity),
                      child: SizedBox(
                        width: BoardLayout.boardW,
                        height: BoardLayout.boardH,
                        child: BoardCorkCanvas(
                          dark: dark,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              ..._buildBoardItems(context, dark: dark),
                              // A household keepsake (plan 072), pinned beside
                              // the summary band.
                              Positioned(
                                left: BoardLayout.summaryRight +
                                    BoardLayout.summaryGap,
                                top: BoardLayout.margin,
                                child: BoardKeepsake(
                                  groupId: widget.groupId,
                                  width: BoardLayout.cardW * 1.4,
                                ),
                              ),
                              if (_board.posts.isEmpty)
                                Positioned(
                                  left: BoardLayout.margin,
                                  top: BoardLayout.margin +
                                      BoardLayout.summaryBandH,
                                  width: BoardLayout.summaryRight -
                                      BoardLayout.margin,
                                  child: BoardEmptyHint(
                                      dark: dark, onAdd: _composeNote),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],

                // Top controls
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(MitlistSpacing.md),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Takes the room, so add and close stay together at the
                        // right however wide the presence bar is.
                        Expanded(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // A phone board fills the screen it was opened
                              // from, so a "Pinwall" label only repeats it.
                              if (!phone) ...[
                                BoardChip(
                                  label: l10n.pinwallBoardLabel,
                                  icon: Icons.push_pin_outlined,
                                  dark: dark,
                                ),
                                const SizedBox(width: MitlistSpacing.sm),
                              ],
                              Flexible(
                                child: BoardPresenceBar(
                                  groupId: widget.groupId,
                                  meId: widget.me?.id,
                                  dark: dark,
                                ),
                              ),
                            ],
                          ),
                        ),
                        // With the board's other controls, not floating over the
                        // notes in a corner. An empty board has its one way to
                        // pin the first note in its middle instead.
                        if (_board.posts.isNotEmpty) ...[
                          const SizedBox(width: MitlistSpacing.sm),
                          BoardAddNoteButton(
                            dark: dark,
                            compact: phone,
                            onTap: _composeNote,
                          ),
                        ],
                        const SizedBox(width: MitlistSpacing.sm),
                        BoardCloseButton(
                          dark: dark,
                          onClose: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                  ),
                ),

                // Pan/zoom hint
                if (_board.posts.isNotEmpty && !phone)
                  AnimatedPositioned(
                    duration: MitlistAnimations.resolve(
                        context, SpringCurve.settleTime(MitlistSprings.settle)),
                    curve: const SpringCurve(MitlistSprings.settle),
                    bottom: _showHint ? 32 : -40,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: Center(
                        child: Padding(
                          // Leaves the chip room to shrink rather than run off the
                          // screen once the hint is translated and text-scaled up.
                          padding: const EdgeInsets.symmetric(
                              horizontal: MitlistSpacing.lg),
                          child: BoardChip(
                            label: l10n.pinwallDragHint,
                            icon: Icons.open_with_rounded,
                            dark: dark,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Resolves what the board needs from the app's state when it opens as a
/// route: the household on screen, the signed-in person, and the notes so
/// far (the board follows the live list from there).
class _PinwallBoardRoute extends ConsumerWidget {
  const _PinwallBoardRoute({this.focusPostId});

  final String? focusPostId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(cachedGroupsProvider).valueOrNull;
    final groupId = groups == null
        ? null
        : resolveActiveGroupId(groups, ref.watch(currentGroupIdProvider));
    if (!isValidGroupId(groupId)) {
      final dark = Theme.of(context).brightness == Brightness.dark;
      return ColoredBox(
        color:
            dark ? MitlistColors.pinwallBoardDark : MitlistColors.pinwallBoard,
      );
    }
    final me = ref.watch(authServiceProviderAsync).valueOrNull?.cachedMe;
    final posts =
        ref.watch(pinwallPostsByGroupProvider(groupId!)).valueOrNull ??
            const <PinwallPost>[];
    return PinwallBoardScreen(
      key: ValueKey(groupId),
      groupId: groupId,
      me: me,
      posts: posts,
      focusPostId: focusPostId,
    );
  }
}

// ─── Cork canvas with grain ───────────────────────────────────────────────────

void _openLinkedEntity(BuildContext context, PinwallPost post) {
  final id = post.linkedEntityId;
  switch (post.linkedEntityType) {
    case 'list':
      if (id != null && id.isNotEmpty) {
        context.goNamed('listDetail', pathParameters: {'listId': id});
      } else {
        context.goNamed('lists');
      }
    case 'chore':
      context.goNamed('chores');
    case 'expense':
      context.goNamed('money');
  }
}

// ─── Board summary artifacts ─────────────────────────────────────────────────

/// A soft accent wash over a note while [on], fading in quickly and out
/// slowly. With reduced motion it comes and goes without fading.
class PinwallFocusWash extends StatelessWidget {
  const PinwallFocusWash({super.key, required this.on, required this.child});

  final bool on;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final wash = Theme.of(context).colorScheme.primary;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: on ? 1 : 0),
      duration: MitlistAnimations.resolve(
        context,
        on ? MitlistAnimations.fast : MitlistAnimations.slow,
      ),
      curve: MitlistAnimations.easeMove,
      builder: (context, t, child) => DecoratedBox(
        key: const ValueKey('pinwall-focus-wash'),
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(color: wash.withValues(alpha: 0.16 * t)),
        child: child,
      ),
      child: child,
    );
  }
}
