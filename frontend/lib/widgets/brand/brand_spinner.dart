import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../theme/animations.dart';
import 'brand_mark.dart';

/// How the spinner moves: brand/tools/spinner.mjs in Dart, number for
/// number (test/widgets/brand/brand_spinner_test.dart holds both to
/// brand/motion/spinner.json). One turn is [MitlistAnimations.spinnerTurn].
abstract final class SpinnerMotion {
  /// The box the parts are drawn in.
  static const box = 64.0;

  /// How much faster and slower than even the tail goes within a turn: it
  /// lingers where the mark has it, then whips round.
  static const swish = 0.62;

  /// Degrees the acorn leans either way, and how late in the turn.
  static const nod = 7.0, late = 0.2;

  /// What the tail turns round, and the acorn leans round, in the box.
  static const tailMiddle = Offset(32, 32), acornMiddle = Offset(32, 32.6);

  /// Degrees the tail has turned at [t] (0 to 1, one turn).
  static double tailAt(double t) =>
      360 * (t - swish * math.sin(2 * math.pi * t) / (2 * math.pi));

  /// Degrees the acorn leans at [t]: jostled a little by the tail as it
  /// passes, a beat late.
  static double acornAt(double t) => nod * math.sin(2 * math.pi * (t - late));

  /// When in a turn (0 to 1) the tail stands at [degrees]: where a spinner
  /// that was turned by hand goes on by itself.
  static double timeAt(double degrees) {
    final want = degrees % 360;
    var low = 0.0, high = 1.0;
    for (var i = 0; i < 24; i++) {
      final mid = (low + high) / 2;
      if (tailAt(mid) < want) {
        low = mid;
      } else {
        high = mid;
      }
    }
    return (low + high) / 2;
  }
}

/// The brand's spinner: what is left of the mark when the squirrel steps
/// out. Its tail turns round the acorn it guards.
///
/// Painted by the app from the kit's drawing, in a layer of its own, so a
/// frame of it repaints nothing else and rebuilds nothing. In colour, or in
/// one [ink] (on a solid button, the label's colour). With reduced motion it
/// stands as the mark has it and only breathes. To a screen reader it is the
/// loading spinner the platform's was.
class BrandSpinner extends StatefulWidget {
  const BrandSpinner({
    super.key,
    required this.size,
    this.ink,
    this.held,
    this.semanticsLabel,
  });

  /// Width and height.
  final double size;

  /// One colour for all of it; the squirrel's own colours when null.
  final Color? ink;

  /// While this has a value the tail does not turn by itself: it stands
  /// that many turns round (a pull turns it). Back at null it goes on from
  /// where it was left.
  final ValueListenable<double?>? held;

  final String? semanticsLabel;

  @override
  State<BrandSpinner> createState() => _BrandSpinnerState();
}

class _BrandSpinnerState extends State<BrandSpinner>
    with TickerProviderStateMixin {
  late final _turn = AnimationController(
    vsync: this,
    duration: MitlistAnimations.spinnerTurn,
  );
  AnimationController? _breath;
  bool _moves = true;
  double? _heldAt;

  @override
  void initState() {
    super.initState();
    widget.held?.addListener(_onHeld);
    _heldAt = widget.held?.value;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _moves = MitlistAnimations.enabled(context);
    _go();
  }

  @override
  void didUpdateWidget(BrandSpinner old) {
    super.didUpdateWidget(old);
    if (old.held != widget.held) {
      old.held?.removeListener(_onHeld);
      widget.held?.addListener(_onHeld);
      _onHeld();
    }
  }

  void _onHeld() {
    final at = widget.held?.value;
    if (at == null && _heldAt != null) {
      // Let go: on from where the hand left it.
      _turn.value = SpinnerMotion.timeAt(_heldAt! * 360);
    }
    final changes = (at == null) != (_heldAt == null);
    _heldAt = at;
    _go();
    if (changes && mounted) setState(() {});
  }

  /// Turns, stands or breathes, as things are.
  void _go() {
    final spins = _moves && _heldAt == null;
    if (spins) {
      if (!_turn.isAnimating) _turn.repeat();
    } else {
      _turn.stop();
      if (!_moves) _turn.value = 0;
    }
    if (!_moves && _heldAt == null) {
      (_breath ??= AnimationController(
        vsync: this,
        duration: MitlistAnimations.spinnerBreath ~/ 2,
      ))
          .repeat(reverse: true);
    } else {
      _breath?.stop();
      _breath?.value = 0;
    }
  }

  @override
  void dispose() {
    widget.held?.removeListener(_onHeld);
    _turn.dispose();
    _breath?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget spinner = CustomPaint(
      size: Size.square(widget.size),
      painter: _SpinnerPainter(
        turn: _turn,
        held: widget.held,
        stands: !_moves,
        ink: widget.ink,
      ),
    );
    final breath = _breath;
    if (breath != null && !_moves && _heldAt == null) {
      spinner = FadeTransition(
        opacity: breath.drive(Tween(begin: 1.0, end: 0.45)
            .chain(CurveTween(curve: Curves.easeInOut))),
        child: spinner,
      );
    }
    return Semantics(
      label: widget.semanticsLabel,
      role: SemanticsRole.loadingSpinner,
      // Its own layer: a frame of it repaints nothing around it.
      child: RepaintBoundary(child: spinner),
    );
  }
}

class _SpinnerPainter extends CustomPainter {
  _SpinnerPainter({
    required this.turn,
    required this.held,
    required this.stands,
    required this.ink,
  }) : super(repaint: Listenable.merge([turn, held]));

  final Animation<double> turn;
  final ValueListenable<double?>? held;

  /// Reduced motion: as the mark has it.
  final bool stands;
  final Color? ink;

  @override
  void paint(Canvas canvas, Size size) {
    final double tail, acorn;
    if (held?.value case final turns?) {
      tail = 360 * turns;
      acorn = SpinnerMotion.acornAt(turns);
    } else if (stands) {
      tail = 0;
      acorn = 0;
    } else {
      tail = SpinnerMotion.tailAt(turn.value);
      acorn = SpinnerMotion.acornAt(turn.value);
    }
    final scale = size.shortestSide / SpinnerMotion.box;
    canvas
      ..save()
      ..translate(
        (size.width - SpinnerMotion.box * scale) / 2,
        (size.height - SpinnerMotion.box * scale) / 2,
      )
      ..scale(scale);
    _turned(
      canvas,
      ink == null ? BrandDrawing.spinnerTail : BrandDrawing.spinnerTailInk,
      SpinnerMotion.tailMiddle,
      tail,
    );
    _turned(
      canvas,
      ink == null ? BrandDrawing.spinnerAcorn : BrandDrawing.spinnerAcornInk,
      SpinnerMotion.acornMiddle,
      acorn,
    );
    canvas.restore();
  }

  void _turned(Canvas canvas, BrandDrawing part, Offset round, double degrees) {
    canvas
      ..save()
      ..translate(round.dx, round.dy)
      ..rotate(degrees * math.pi / 180)
      ..translate(-round.dx, -round.dy);
    part.paintShapes(canvas, ink: ink);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SpinnerPainter old) =>
      old.turn != turn ||
      old.held != held ||
      old.stands != stands ||
      old.ink != ink;
}
