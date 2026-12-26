import 'package:flutter/material.dart';

import '../../theme/animations.dart';

/// A figure that rolls like an odometer when it changes (plan 072, law 5):
/// each digit turns on its own [MitlistSprings.roll] spring, the lower
/// places a beat behind, with a hint of motion blur while it turns. Money
/// passes [MitlistTypography.figure] as [style].
///
/// Only the digits repaint while it rolls (a custom painter over cached
/// glyphs), never the row; at rest it is one painted string. [onLocked] is
/// the contact frame: the last digit locking into place. With reduced
/// motion the new figure is simply there.
class RollingFigure extends StatefulWidget {
  const RollingFigure({
    super.key,
    required this.text,
    required this.style,
    this.semanticsLabel,
    this.speed = 1,
    this.onLocked,
    this.from,
  });

  /// Rolls from this figure rather than the one shown before (a thread's
  /// start, plan 072: Money opened after a shop moved the balance rolls
  /// from where it was). Read when it is first given or changes.
  final String? from;

  /// The figure as written ("€42.80", "1 204").
  final String text;
  final TextStyle? style;
  final String? semanticsLabel;
  final double speed;
  final VoidCallback? onLocked;

  @override
  State<RollingFigure> createState() => _RollingFigureState();
}

class _RollingFigureState extends State<RollingFigure>
    with TickerProviderStateMixin {
  /// One spring per character place, counted from the right, its value the
  /// digit shown (fractions between digits while turning).
  final List<SpringMotion> _wheels = [];
  late String _shown;
  final _repaint = _Ping();

  /// A [RollingFigure.from] to roll from once the figure can read whether
  /// motion is on.
  String? _rollFromStart;

  @override
  void initState() {
    super.initState();
    _shown = widget.text;
    final from = widget.from;
    if (from != null && from != widget.text) _rollFromStart = from;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final from = _rollFromStart;
    if (from == null) return;
    _rollFromStart = null;
    _roll(from);
  }

  @override
  void didUpdateWidget(RollingFigure old) {
    super.didUpdateWidget(old);
    final start = widget.from;
    if (start != null && start != old.from && start != widget.text) {
      _shown = widget.text;
      _roll(start);
      return;
    }
    if (old.text == widget.text) return;
    final from = _shown;
    _shown = widget.text;
    _roll(from);
  }

  /// Rolls each place from [from]'s digit to the figure's.
  void _roll(String from) {
    if (!MitlistAnimations.enabled(context)) {
      for (final wheel in _wheels) {
        wheel.dispose();
      }
      _wheels.clear();
      _repaint.ping();
      widget.onLocked?.call();
      return;
    }
    var pending = 0;
    final n = widget.text.length;
    while (_wheels.length < n) {
      _wheels.add(SpringMotion(vsync: this, spring: MitlistSprings.roll)
        ..addListener(_repaint.ping));
    }
    // Places are counted from the right, so a figure that gains or loses a
    // digit ("€12.00" to "€0.00") rolls the places both have and the rest
    // simply arrive or go.
    for (var place = 0; place < n; place++) {
      final i = n - 1 - place;
      final j = from.length - 1 - place;
      final a = j >= 0 ? _digit(from[j]) : null;
      final b = _digit(widget.text[i]);
      final wheel = _wheels[place];
      if (a == null || b == null) {
        wheel.jump(b?.toDouble() ?? 0);
        continue;
      }
      if (!wheel.isMoving) wheel.jump(a.toDouble());
      if (a == b && !wheel.isMoving) continue;
      pending++;
      // Higher places lead; the ones follow a beat behind.
      final lag = 1 + place * 0.08;
      wheel.to(b.toDouble(), speed: widget.speed / lag).whenComplete(() {
        if (--pending == 0 && mounted) widget.onLocked?.call();
      });
    }
    if (pending == 0) widget.onLocked?.call();
    _repaint.ping();
  }

  static int? _digit(String c) {
    final u = c.codeUnitAt(0) - 0x30;
    return u >= 0 && u <= 9 ? u : null;
  }

  @override
  void dispose() {
    for (final wheel in _wheels) {
      wheel.dispose();
    }
    _repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    final still = Text(
      widget.text,
      style: style,
      maxLines: 1,
      semanticsLabel: widget.semanticsLabel,
    );
    if (_wheels.isEmpty) return still;
    // The still text keeps the figure's size and its semantics; the
    // painter draws over a transparent copy.
    return Stack(
      children: [
        // Unseen, but still said: the painted digits say nothing.
        Opacity(opacity: 0, alwaysIncludeSemantics: true, child: still),
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _OdometerPainter(
                text: widget.text,
                style: style,
                direction: Directionality.of(context),
                scaler: MediaQuery.textScalerOf(context),
                wheels: _wheels,
                repaint: _repaint,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Ping extends ChangeNotifier {
  void ping() => notifyListeners();
}

class _OdometerPainter extends CustomPainter {
  _OdometerPainter({
    required this.text,
    required this.style,
    required this.direction,
    required this.scaler,
    required this.wheels,
    super.repaint,
  });

  final String text;
  final TextStyle style;
  final TextDirection direction;
  final TextScaler scaler;
  final List<SpringMotion> wheels;

  static final Map<(String, TextStyle, double), TextPainter> _glyphs = {};

  TextPainter _glyph(String c) {
    final key = (c, style, scaler.scale(1));
    return _glyphs.putIfAbsent(key, () {
      if (_glyphs.length > 256) _glyphs.clear();
      return TextPainter(
        text: TextSpan(text: c, style: style),
        textDirection: direction,
        textScaler: scaler,
      )..layout();
    });
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    var x = 0.0;
    final n = text.length;
    for (var i = 0; i < n; i++) {
      final c = text[i];
      final place = n - 1 - i;
      final wheel = place < wheels.length ? wheels[place] : null;
      final glyph = _glyph(c);
      final h = glyph.height;
      final digit = _RollingFigureState._digit(c);
      if (digit == null || wheel == null) {
        glyph.paint(canvas, Offset(x, 0));
        x += glyph.width;
        continue;
      }
      final value = wheel.value;
      final low = value.floor();
      final f = value - low;
      // Blur: a faint ghost trailing the turn, by its speed.
      final blur = (wheel.velocity.abs() / 40).clamp(0.0, 0.35);
      for (final (d, dy) in [(low, -f * h), (low + 1, (1 - f) * h)]) {
        if (dy.abs() >= h) continue;
        final g = _glyph('${((d % 10) + 10) % 10}');
        g.paint(canvas, Offset(x, dy));
        if (blur > 0.02) {
          canvas.saveLayer(
            Rect.fromLTWH(x, dy - h, g.width, h * 3),
            Paint()..color = Color.fromRGBO(0, 0, 0, blur),
          );
          g.paint(canvas, Offset(x, dy - wheel.velocity.sign * h * 0.12));
          canvas.restore();
        }
      }
      x += glyph.width;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OdometerPainter old) =>
      old.text != text || old.style != style;
}
