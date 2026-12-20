import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../theme/animations.dart';
import '../ink_shaders.dart';

/// Two people's inks flowing together into one bar (plan 072): kept for a
/// balance reaching zero and for a merge (Restraint). Plays once when
/// [met] turns on, on the [MitlistSprings.settle] spring, then stops; the
/// plain version (no shader) is the settled bar in the two inks.
class InkFlow extends StatefulWidget {
  const InkFlow({
    super.key,
    required this.inkA,
    required this.inkB,
    required this.met,
    this.height = 12,
  });

  final Color inkA;
  final Color inkB;
  final bool met;
  final double height;

  @override
  State<InkFlow> createState() => _InkFlowState();
}

class _InkFlowState extends State<InkFlow> with TickerProviderStateMixin {
  late final SpringMotion _meet = SpringMotion(
    vsync: this,
    spring: MitlistSprings.settle,
    value: widget.met ? 1 : 0,
  );
  ui.FragmentShader? _shader;

  @override
  void didUpdateWidget(InkFlow old) {
    super.didUpdateWidget(old);
    if (old.met == widget.met) return;
    final motion = MitlistAnimations.enabled(context);
    final program = InkShaders.flow;
    if (motion && program != null && widget.met) {
      _shader ??= program.fragmentShader();
    }
    _meet.to(widget.met ? 1 : 0, animate: motion).whenCompleteOrCancel(() {
      // Settled: the shader goes; the plain bar is the same picture.
      _shader?.dispose();
      _shader = null;
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _meet.dispose();
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _FlowPainter(
            meet: _meet,
            inkA: widget.inkA,
            inkB: widget.inkB,
            shader: _shader,
          ),
        ),
      ),
    );
  }
}

class _FlowPainter extends CustomPainter {
  _FlowPainter({
    required this.meet,
    required this.inkA,
    required this.inkB,
    this.shader,
  }) : super(repaint: meet);

  final SpringMotion meet;
  final Color inkA;
  final Color inkB;
  final ui.FragmentShader? shader;

  @override
  void paint(Canvas canvas, Size size) {
    final m = meet.value.clamp(0.0, 1.0);
    final shader = this.shader;
    if (shader != null && meet.isMoving) {
      shader
        ..setFloat(0, size.width)
        ..setFloat(1, size.height)
        ..setFloat(2, inkA.r)
        ..setFloat(3, inkA.g)
        ..setFloat(4, inkA.b)
        ..setFloat(5, 1)
        ..setFloat(6, inkB.r)
        ..setFloat(7, inkB.g)
        ..setFloat(8, inkB.b)
        ..setFloat(9, 1)
        ..setFloat(10, m);
      canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
      return;
    }
    // Plain: each ink from its end, meeting in the middle as they settle.
    final half = size.width / 2 * m;
    final r = Radius.circular(size.height / 2);
    final paintA = Paint()..color = inkA;
    final paintB = Paint()..color = inkB;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 0, half + size.height, size.height), r),
      paintA,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(size.width - half - size.height, 0, half + size.height,
            size.height),
        r,
      ),
      paintB,
    );
  }

  @override
  bool shouldRepaint(_FlowPainter old) =>
      old.inkA != inkA || old.inkB != inkB || old.shader != shader;
}
