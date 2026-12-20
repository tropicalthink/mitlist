import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../theme/animations.dart';
import '../ink.dart';
import '../ink_shaders.dart';
import '../moment_director.dart';
import '../pen.dart';
import 're_ink.dart';

/// A mark drawn over time in a person's hand (plan 072): a tick, a strike
/// through words, a line under a whole.
///
/// When [drawn] turns on the pen draws the stroke on the [MitlistSprings.ink]
/// spring (faster at a higher [speed], slower in a slow hand), the fresh ink
/// has a wet rim that dries over [MitlistAnimations.inkDry] to [strength],
/// and the pen's lift is the contact frame ([onLifted]; with [own] the
/// director plays the pen's haptic along the stroke). When [drawn] turns off
/// the pen runs backwards, as undo plays a moment backwards (law 4).
///
/// At rest it is one cached path filled once: no ticker, no shader. With
/// reduced motion, or [animate] off, it shows its end state at once.
class InkStroke extends StatefulWidget {
  const InkStroke({
    super.key,
    required this.kind,
    required this.drawn,
    required this.hand,
    required this.ink,
    this.strength = 1,
    this.own = false,
    this.animate = true,
    this.speed = 1,
    this.delay = Duration.zero,
    this.onLifted,
    this.size,
  });

  final StrokeKind kind;
  final bool drawn;
  final InkHand hand;

  /// The ink at full strength.
  final Color ink;

  /// How strong the dry mark stays: 1 for a tick, [InkColor.faint] for a
  /// strike over words.
  final double strength;

  /// Drawn by the person's own hand: the pen's haptic plays along it.
  final bool own;

  /// False shows a change at once (a row built already ticked).
  final bool animate;

  /// Tempo (law 4).
  final double speed;

  /// Waits this long before the pen lands (a strike after its tick).
  final Duration delay;

  /// The pen lifted: the stroke is whole.
  final VoidCallback? onLifted;

  /// The stroke's box; null fills the parent.
  final Size? size;

  /// How long the pen takes to draw a stroke at [speed] (a strike waits
  /// for part of its tick's).
  static Duration strokeTime(double speed) => _InkStrokeState.strokeTime(speed);

  @override
  State<InkStroke> createState() => _InkStrokeState();
}

class _InkStrokeState extends State<InkStroke> with TickerProviderStateMixin {
  /// The pen's progress through its time, 0 to 1. Made on the first draw.
  SpringMotion? _pen;

  /// 1 just written, 0 dry. A fade, so a duration.
  AnimationController? _wet;
  ui.FragmentShader? _rim;
  Timer? _delay;
  bool _lifted = true;
  bool _nativeHaptic = false;
  MomentDirector? _director;
  late final _repaint = _Repaint();

  double get _progress => _pen?.value ?? (widget.drawn ? 1 : 0);
  double get _wetness => _wet?.value ?? 0;

  @override
  void didUpdateWidget(InkStroke old) {
    super.didUpdateWidget(old);
    if (old.drawn == widget.drawn) {
      if (old.ink != widget.ink || old.hand != widget.hand) _repaint.ping();
      return;
    }
    final motion = widget.animate && MitlistAnimations.enabled(context);
    if (!motion) {
      _delay?.cancel();
      _pen?.jump(widget.drawn ? 1 : 0);
      _wet?.value = 0;
      _repaint.ping();
      if (widget.drawn) {
        // The end state at once; the contact (and its haptic, for the
        // person's own mark) right after this frame.
        final director = _director ??= MomentDirector.of(context);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (widget.own && widget.animate) director.contact();
          widget.onLifted?.call();
        });
      }
      return;
    }
    if (widget.drawn) {
      _delay?.cancel();
      if (widget.delay > Duration.zero) {
        _pen?.jump(0);
        _repaint.ping();
        _delay = Timer(widget.delay, _draw);
      } else {
        _draw();
      }
    } else {
      _erase();
    }
  }

  SpringMotion _penMotion() => _pen ??= SpringMotion(
        vsync: this,
        spring: MitlistSprings.ink,
        value: widget.drawn ? 0 : 1,
      )..addListener(_onPen);

  void _draw() {
    if (!mounted) return;
    final pen = _penMotion();
    final wet = _wet ??= AnimationController(
      vsync: this,
      duration: MitlistAnimations.inkDry,
    )..addListener(_repaint.ping);
    final speed = widget.speed / widget.hand.pace;
    _lifted = false;
    _nativeHaptic = false;
    final director = _director ??= MomentDirector.of(context);
    director.motionStarted();
    if (widget.own) {
      unawaited(director
          .penStroke(strokeTime(speed), weight: widget.hand.weight)
          .then((played) => _nativeHaptic = played));
    }
    final program = InkShaders.ink;
    if (program != null) {
      _rim?.dispose();
      _rim = program.fragmentShader();
    }
    wet.value = 1;
    // From wherever the pen is (an erase taken back mid-way), with the
    // speed it has.
    pen.to(1, speed: speed).whenCompleteOrCancel(() {
      director.motionEnded();
    });
  }

  void _erase() {
    _delay?.cancel();
    final pen = _penMotion();
    _wet?.value = 0;
    // Backwards, brisker than writing.
    pen.to(0, speed: widget.speed * 1.6);
  }

  void _onPen() {
    final value = _pen!.value;
    if (!_lifted && value >= 0.985) {
      _lifted = true;
      // The contact frame: the pen leaves the paper and the ink starts to
      // dry.
      if (widget.own && !_nativeHaptic) {
        (_director ??= MomentDirector.of(context)).contact();
      }
      widget.onLifted?.call();
      _wet?.reverse(from: 1).whenCompleteOrCancel(_dried);
    }
    _repaint.ping();
  }

  void _dried() {
    // Dry: nothing left to run. A cancel at dispose lands here after the
    // painter's notifier is gone.
    if (!mounted) return;
    _rim?.dispose();
    _rim = null;
    _repaint.ping();
  }

  /// How long the pen takes to cover 98.5% of the stroke at [speed].
  static Duration strokeTime(double speed) {
    final key = (speed * 100).round();
    return _strokeTimes.putIfAbsent(key, () {
      final sim = SpringSimulation(
        MitlistSprings.tempo(MitlistSprings.ink, speed),
        0,
        1,
        0,
      );
      var t = 0.0;
      while (t < 2 && sim.x(t) < 0.985) {
        t += 0.004;
      }
      return Duration(microseconds: (t * 1e6).round());
    });
  }

  static final Map<int, Duration> _strokeTimes = {};

  @override
  void dispose() {
    _delay?.cancel();
    if (_pen?.isMoving ?? false) _director?.motionEnded();
    _pen?.dispose();
    _wet?.dispose();
    _rim?.dispose();
    _repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A merge playing above re-inks this mark if it is the guest's or the
    // person's: its colour is read at paint time (plan 072, thread 9).
    final reInk = ReInk.of(context);
    Color Function(Color)? tint;
    Listenable repaint = _repaint;
    if (reInk != null && reInk.coversHand(widget.hand)) {
      final (from, to) = reInk.inks(Theme.of(context));
      tint = (_) => reInk.blend(from, to);
      repaint = Listenable.merge([_repaint, reInk.progress]);
    }
    final painter = InkStrokePainter(
      kind: widget.kind,
      hand: widget.hand,
      ink: widget.ink,
      strength: widget.strength,
      progress: () => _progress,
      wetness: () => _wetness,
      rim: () => _rim,
      tint: tint,
      repaint: repaint,
    );
    return RepaintBoundary(
      child: CustomPaint(size: widget.size ?? Size.infinite, painter: painter),
    );
  }
}

class _Repaint extends ChangeNotifier {
  void ping() => notifyListeners();
}

/// Paints a [PenStroke] at a progress, wet or dry. Shared by every piece
/// that draws ink.
class InkStrokePainter extends CustomPainter {
  InkStrokePainter({
    required this.kind,
    required this.hand,
    required this.ink,
    required this.strength,
    required this.progress,
    required this.wetness,
    this.rim,
    this.tint,
    super.repaint,
  });

  final StrokeKind kind;
  final InkHand hand;
  final Color ink;
  final double strength;
  final double Function() progress;
  final double Function() wetness;
  final ui.FragmentShader? Function()? rim;

  /// The colour to paint in instead of [ink], read each frame (a merge
  /// re-inking the mark).
  final Color Function(Color ink)? tint;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress().clamp(0.0, 1.0);
    if (t <= 0 || size.isEmpty) return;
    final stroke = PenStroke.of(hand, kind, size);
    final path = stroke.pathAt(t);
    if (path == null) return;
    final wet = wetness().clamp(0.0, 1.0);
    final ink = tint?.call(this.ink) ?? this.ink;
    paintInk(
        canvas, path, ink, (strength + (1 - strength) * wet * 0.7) * ink.a);
    final shader = rim?.call();
    if (shader != null && wet > 0.01) {
      shader
        ..setFloat(0, ink.r)
        ..setFloat(1, ink.g)
        ..setFloat(2, ink.b)
        ..setFloat(3, 1)
        ..setFloat(4, wet)
        ..setFloat(5, (hand.seed % 997).toDouble());
      canvas.drawPath(
        path,
        Paint()
          ..shader = shader
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 0.6 + 1.4 * wet,
      );
    }
  }

  /// Fills [path] with [ink] at [alpha], through the paper grain when it is
  /// baked (dry pigment settles in the grain), else flat.
  static void paintInk(Canvas canvas, Path path, Color ink, double alpha) {
    final grain = InkShaders.grain;
    final colour = ink.withValues(alpha: alpha.clamp(0.0, 1.0));
    final paint = Paint()..isAntiAlias = true;
    if (grain != null) {
      paint
        ..shader = ImageShader(
          grain,
          TileMode.repeated,
          TileMode.repeated,
          _identity,
        )
        ..colorFilter = ColorFilter.mode(colour, BlendMode.modulate);
    } else {
      paint.color = colour;
    }
    canvas.drawPath(path, paint);
  }

  static final Float64List _identity =
      Float64List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);

  @override
  bool shouldRepaint(InkStrokePainter old) =>
      old.kind != kind ||
      old.hand != hand ||
      old.ink != ink ||
      old.strength != strength ||
      old.tint != tint;
}
