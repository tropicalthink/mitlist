import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/animations.dart';
import '../../widgets/brand/brand_mark.dart';
import '../moment_director.dart';

/// An acorn somebody gives in thanks, where it stays: behind the chore it is
/// for. Simply there, or on its way: [thrown] from where the giver's finger
/// was, or [dropped] beside the words that say who gave it.
///
/// It goes through the air as a thing does (straight on, up and down again)
/// and gives a little where it lands. Only its picture travels: its place is
/// kept from the first frame. Given here it is felt once, as it lands; one a
/// housemate gives is not (D-84). With reduced motion it is simply there.
class GivenAcorn extends StatefulWidget {
  const GivenAcorn({super.key, this.size = side})
      : from = null,
        up = 0,
        own = false,
        delay = Duration.zero;

  /// Handed over by the reader. [from] is where it leaves, in global
  /// coordinates; without one it hops where it stands.
  const GivenAcorn.thrown({super.key, this.size = side, this.from})
      : up = from == null ? 15 : 26,
        own = true,
        delay = Duration.zero;

  /// One the reader is given falls in from a little above.
  const GivenAcorn.dropped({super.key, this.size = side})
      : from = null,
        up = -34,
        own = false,
        delay = const Duration(milliseconds: 360);

  /// As high as the letters beside it.
  static const double side = 21;

  final double size;
  final Offset? from;

  /// How high it goes; below zero it only comes down from there.
  final double up;
  final bool own;
  final Duration delay;

  @override
  State<GivenAcorn> createState() => _GivenAcornState();
}

class _GivenAcornState extends State<GivenAcorn> with TickerProviderStateMixin {
  AnimationController? _way;
  SpringMotion? _give;
  bool _began = false;

  /// From its place to where it left, once its place is known.
  Offset? _off;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _set();
  }

  @override
  void didUpdateWidget(GivenAcorn old) {
    super.didUpdateWidget(old);
    if (old.up == 0) _set();
  }

  void _set() {
    if (_began || widget.up == 0) return;
    _began = true;
    if (!MitlistAnimations.enabled(context)) {
      if (widget.own) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _felt());
      }
      return;
    }
    _give = SpringMotion(vsync: this, spring: MitlistSprings.settle);
    _way = AnimationController(
      vsync: this,
      duration: widget.delay + MitlistAnimations.throwAcross,
    )..forward().whenCompleteOrCancel(_land);
  }

  void _land() {
    if (!mounted) return;
    if (widget.own) _felt();
    // The way down goes on for a moment: it gives, and stands.
    _give!.to(0, velocity: 34);
  }

  void _felt() {
    if (mounted) MomentDirector.of(context).contact();
  }

  @override
  void dispose() {
    _way?.dispose();
    _give?.dispose();
    super.dispose();
  }

  Offset _start() {
    final from = widget.from;
    if (from == null) return Offset.zero;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return Offset.zero;
    return from - box.localToGlobal(Offset.zero);
  }

  @override
  Widget build(BuildContext context) {
    final acorn = BrandAcorn(size: widget.size);
    final way = _way, give = _give;
    if (way == null || give == null) return acorn;
    final wait = widget.delay.inMicroseconds /
        (widget.delay + MitlistAnimations.throwAcross).inMicroseconds;
    return AnimatedBuilder(
      animation: Listenable.merge([way, give]),
      builder: (context, acorn) {
        if (way.isCompleted && !give.isMoving) return acorn!;
        final u = ((way.value - wait) / (1 - wait)).clamp(0.0, 1.0);
        if (u > 0) _off ??= _start();
        final off = (_off ?? Offset.zero) * (1 - u);
        final falls = widget.up < 0;
        final height = falls
            ? widget.up * (1 - u * u)
            : -(widget.up + (_off?.dx.abs() ?? 0) * 0.16) * 4 * u * (1 - u);
        final turn = falls ? -0.7 * (1 - u) : -0.45 * math.sin(math.pi * u);
        final pressed = give.value;
        return Opacity(
          opacity: falls ? (u * 4).clamp(0.0, 1.0) : 1,
          child: Transform(
            alignment: Alignment.bottomCenter,
            transformHitTests: false,
            transform: Matrix4.translationValues(off.dx, off.dy + height, 0)
              ..rotateZ(turn + 0.12 * pressed)
              ..scaleByDouble(1 + 0.08 * pressed, 1 - 0.1 * pressed, 1, 1),
            child: acorn,
          ),
        );
      },
      child: acorn,
    );
  }
}
