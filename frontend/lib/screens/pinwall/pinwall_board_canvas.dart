// The cork itself and what moves on it: the board surface, the wall
// around it, a note's pin-in and drag handle, and the empty-board hint.

import 'package:flutter/material.dart';
import '../../moments/pieces/settle_move.dart';
import '../../theme/animations.dart';
import '../../theme/colors.dart';
import '../../theme/spacing.dart';
import '../../l10n/app_localizations.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_icon.dart';

/// The cork board itself: a filled, wood-framed surface that casts a soft
/// shadow onto the wall behind it, so the whole board reads as one physical
/// object you can pan around rather than a bottomless field of cork.
class BoardCorkCanvas extends StatelessWidget {
  const BoardCorkCanvas({super.key, required this.dark, required this.child});

  final bool dark;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cork =
        dark ? MitlistColors.pinwallBoardDark : MitlistColors.pinwallBoard;
    final frame = dark
        ? MitlistColors.pinwallBoardBorderDark
        : MitlistColors.pinwallBoardBorder;

    return Container(
      decoration: BoxDecoration(
        color: cork,
        border: Border.all(color: frame, width: 26),
        boxShadow: [
          // Ambient lift off the wall.
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.55 : 0.32),
            blurRadius: 90,
            spreadRadius: 6,
            offset: const Offset(0, 34),
          ),
        ],
      ),
      child: CustomPaint(
        painter: BoardCorkGrainPainter(dark: dark),
        child: child,
      ),
    );
  }
}

class BoardCorkGrainPainter extends CustomPainter {
  const BoardCorkGrainPainter({required this.dark});
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rng = _LCG(seed: 42);
    final grainPaint = Paint()
      ..color = dark
          ? MitlistColors.pinwallBoardBorderDark.withValues(alpha: 0.18)
          : MitlistColors.pinwallBoardBorder.withValues(alpha: 0.12)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < 1200; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height;
      final len = 8 + rng.nextDouble() * 24;
      final drift = (rng.nextDouble() - 0.5) * 0.4;
      canvas.drawLine(
        Offset(x, y),
        Offset(
            x + len * (1 + drift), y + len * 0.15 * (rng.nextDouble() - 0.5)),
        grainPaint,
      );
    }

    final vignettePaint = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.transparent,
          (dark ? Colors.black : MitlistColors.pinwallBoardBorder)
              .withValues(alpha: dark ? 0.22 : 0.10),
        ],
        stops: const [0.55, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, size.height), vignettePaint);
  }

  @override
  bool shouldRepaint(BoardCorkGrainPainter old) => old.dark != dark;
}

// Deterministic pseudo-random (LCG)
class _LCG {
  _LCG({required int seed}) : _s = seed;
  int _s;
  double nextDouble() {
    _s = (_s * 1664525 + 1013904223) & 0xFFFFFFFF;
    return (_s & 0x7FFFFFFF) / 0x7FFFFFFF;
  }
}

// ─── The wall behind the board ────────────────────────────────────────────────

/// A static plaster wall painted behind the pannable cork. It does not move
/// with the board, so panning the cork over it reads as parallax depth and the
/// board feels like a framed object hung in a room.
class BoardWallPainter extends CustomPainter {
  const BoardWallPainter({required this.dark});
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final base =
        dark ? MitlistColors.pinwallWallDark : MitlistColors.pinwallWall;
    canvas.drawRect(rect, Paint()..color = base);

    // Faint vertical plaster streaks for a hand-troweled texture.
    final rng = _LCG(seed: 7);
    final streak = Paint()
      ..color = (dark ? Colors.white : Colors.black)
          .withValues(alpha: dark ? 0.018 : 0.03)
      ..strokeWidth = 1.0;
    final count = (size.width / 26).clamp(8, 80).toInt();
    for (var i = 0; i < count; i++) {
      final x = rng.nextDouble() * size.width;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x + (rng.nextDouble() - 0.5) * 8, size.height),
        streak,
      );
    }

    // Vignette to sink the edges and lift the centered board.
    final vignette = Paint()
      ..shader = RadialGradient(
        radius: 0.9,
        colors: [
          Colors.transparent,
          Colors.black.withValues(alpha: dark ? 0.5 : 0.28),
        ],
        stops: const [0.5, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, vignette);
  }

  @override
  bool shouldRepaint(BoardWallPainter old) => old.dark != dark;
}

// ─── Presence: who's on the board right now ──────────────────────────────────

/// One-shot entrance for a note that arrives live (pinned here, by a
/// housemate, or a keepsake the house found): it is set down from a little
/// above its place on the settle spring ([SettleMove], plan 072), appearing
/// on the way. [onSettled] runs as it comes to rest (at once with reduced
/// motion, where it is simply there).
class BoardPinOnEntrance extends StatelessWidget {
  const BoardPinOnEntrance({super.key, required this.child, this.onSettled});

  final Widget child;
  final VoidCallback? onSettled;

  /// How far above its place a note starts.
  static const double drop = MitlistSpacing.lg;

  @override
  Widget build(BuildContext context) {
    return SettleMove(
      grow: false,
      by: const Offset(0, -drop),
      fadeIn: true,
      onSettled: onSettled,
      child: child,
    );
  }
}

// ─── Empty board state ────────────────────────────────────────────────────────

/// A board with nothing on it: what goes here, and the one way to pin the
/// first note (the top row's add button waits until there is one).
class BoardEmptyHint extends StatelessWidget {
  const BoardEmptyHint({super.key, required this.dark, this.onAdd});
  final bool dark;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // Written on the board itself, not on a note: a note's ink is meant for
    // its paper and disappears on the dark cork.
    // Ink on the light cork: anything fainter falls under 4.5:1.
    final textColor = dark
        ? Theme.of(context).colorScheme.onSurfaceVariant
        : Theme.of(context).colorScheme.onSurface;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(MitlistSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.pinwallEmptyBoard,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: textColor,
                    height: 1.6,
                  ),
            ),
            if (onAdd != null) ...[
              const SizedBox(height: MitlistSpacing.md),
              AppButton(
                key: const ValueKey('pinwall-empty-add'),
                text: l10n.pinwallAddNote,
                icon: const AppIcon(name: 'pushPinOutline'),
                onPressed: onAdd,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ─── Draggable board item (lift + raise-to-front + entrance) ─────────────────

class BoardDraggableItem extends StatelessWidget {
  const BoardDraggableItem({
    super.key,
    required this.position,
    required this.isActive,
    required this.onLift,
    required this.onDrop,
    required this.onDrag,
    required this.child,
    this.entrance,
    this.onSettled,
  });

  final Offset position;
  final bool isActive;

  /// Runs when a note let go of has come to rest in its place (plan 072:
  /// the drop's contact frame).
  final VoidCallback? onSettled;
  final VoidCallback onLift;
  final VoidCallback onDrop;
  final void Function(DragUpdateDetails) onDrag;
  final Widget child;
  final Animation<double>? entrance;

  @override
  Widget build(BuildContext context) {
    Widget body = GestureDetector(
      onPanStart: (_) => onLift(),
      onPanUpdate: onDrag,
      onPanEnd: (_) => onDrop(),
      onPanCancel: onDrop,
      behavior: HitTestBehavior.opaque,
      // Lifted on the snap spring; let go, it settles into place on the
      // settle spring (plan 072).
      child: AnimatedScale(
        scale: isActive ? 1.04 : 1.0,
        duration: MitlistAnimations.resolve(
          context,
          SpringCurve.settleTime(
              isActive ? MitlistSprings.snap : MitlistSprings.settle),
        ),
        curve:
            SpringCurve(isActive ? MitlistSprings.snap : MitlistSprings.settle),
        onEnd: isActive ? null : onSettled,
        child: child,
      ),
    );

    final anim = entrance;
    if (anim != null) {
      body = FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween(begin: 0.72, end: 1.0).animate(anim),
          child: body,
        ),
      );
    }

    return Positioned(
      left: position.dx,
      top: position.dy,
      child: body,
    );
  }
}
