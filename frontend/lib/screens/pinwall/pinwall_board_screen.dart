import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../moments/moment_director.dart';
import '../../models/auth_models.dart';
import '../../models/pinwall_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/group_provider.dart';
import '../../providers/list_provider.dart';
import '../../providers/pinwall_provider.dart';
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
  void dispose() {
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
  /// frame; a card whose note, place in the order and width are unchanged is
  /// handed back as the same widget, so only the moved note's position
  /// changes.
  final Map<String, ({PinwallPost post, int index, double width, Widget card})>
      _cardCache = {};

  @override
  void didUpdateWidget(covariant PinwallBoardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _cardCache.clear();
    _itemCache.clear();
  }

  /// One note as the board shows it. A note that arrived live (after the
  /// first paint) pins on by itself.
  Widget _noteCard(
    BuildContext context,
    PinwallPost post,
    int index, {
    required double width,
  }) {
    final isLive = _initialEntranceById[post.id] == null &&
        _board.enteringIds.contains(post.id);
    final cached = _cardCache[post.id];
    final Widget card;
    if (cached != null &&
        identical(cached.post, post) &&
        cached.index == index &&
        cached.width == width) {
      card = cached.card;
    } else {
      card = _buildNoteCard(context, post, index, width: width);
      _cardCache[post.id] =
          (post: post, index: index, width: width, card: card);
    }
    return isLive ? BoardPinOnEntrance(child: card) : card;
  }

  Widget _buildNoteCard(
    BuildContext context,
    PinwallPost post,
    int index, {
    required double width,
  }) {
    return PinwallNoteCard(
      variant: PinwallNoteCardVariant.board,
      index: index,
      groupId: widget.groupId,
      me: widget.me,
      post: post,
      width: width,
      onOpenLinkedEntity: (ctx) => _openLinkedEntity(ctx, post),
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
                if (_board.posts.isEmpty) BoardEmptyHint(dark: dark),
                for (var i = 0; i < newestFirst.length; i++)
                  Padding(
                    key: newestFirst[i].id == widget.focusPostId
                        ? _focusKey
                        : ValueKey(newestFirst[i].id),
                    padding: const EdgeInsets.only(bottom: MitlistSpacing.lg),
                    child: Center(
                      child: PinwallFocusWash(
                        on: _washId == newestFirst[i].id,
                        child: _noteCard(
                          context,
                          newestFirst[i],
                          i,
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
    final item = BoardDraggableItem(
      key: ValueKey(id),
      position: position,
      isActive: active,
      entrance: entrance,
      onLift: () => _board.lift(id),
      onDrop: _board.drop,
      onDrag: onDrag,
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
          final card =
              _noteCard(context, post, i, width: _board.noteWidth(post));
          return (
            id: id,
            order: 2 + i,
            child: _boardItem(
              id,
              position: _board.positions[id]!,
              entrance: initial,
              onDrag: (d) => _board.onNoteDrag(id, d),
              childKey: card,
              child: () => card,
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

    final phone = MediaQuery.sizeOf(context).shortestSide <
        BoardLayout.freeBoardMinShortestSide;
    _focusAfterFrame(phone: phone);

    // Keep the board in sync with the realtime stream while it's open, so a
    // flatmate pinning or removing a note repaints here without a reopen.
    ref.listen<AsyncValue<List<PinwallPost>>>(
      pinwallPostsByGroupProvider(widget.groupId),
      (_, next) => next.whenData(_board.syncPosts),
    );

    return Scaffold(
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
                              top:
                                  BoardLayout.margin + BoardLayout.summaryBandH,
                              width:
                                  BoardLayout.summaryRight - BoardLayout.margin,
                              child: BoardEmptyHint(dark: dark),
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
                    const SizedBox(width: MitlistSpacing.sm),
                    // With the board's other controls, not floating over the
                    // notes in a corner.
                    BoardAddNoteButton(
                      dark: dark,
                      compact: phone,
                      onTap: _composeNote,
                    ),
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
                duration: SpringCurve.settleTime(MitlistSprings.settle),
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
