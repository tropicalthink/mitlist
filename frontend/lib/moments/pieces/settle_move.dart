import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../theme/animations.dart';

/// A line gliding to its new place (plan 072, law 5): it grows open where it
/// lands on the [MitlistSprings.settle] spring and, given [from] (the
/// global top-left it left, or the add line it was typed in), its words
/// travel from there to here on the same spring.
///
/// Given [by] instead (where it starts, relative to its place), it is set
/// down from there: a note dropped onto the board, or one a housemate moved
/// gliding from where it was. [fadeIn] lets it appear on the way.
///
/// The glide is paint only: the line is laid out at its place from the
/// first frame (touch targets never move under a finger) and only its
/// picture travels. With reduced motion it is simply there.
class SettleMove extends StatefulWidget {
  const SettleMove({
    super.key,
    required this.child,
    this.from,
    this.by,
    this.fadeIn = false,
    this.grow = true,
    this.speed = 1,
    this.onSettled,
  });

  final Widget child;
  final Offset? from;
  final Offset? by;
  final bool fadeIn;
  final bool grow;
  final double speed;
  final VoidCallback? onSettled;

  @override
  State<SettleMove> createState() => _SettleMoveState();
}

class _SettleMoveState extends State<SettleMove> with TickerProviderStateMixin {
  SpringMotion? _size;
  SpringMotion? _glide;

  /// Where the glide started: the widget may be rebuilt without [from]
  /// while it is still travelling.
  Offset? _from;
  Offset? _by;
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_size != null || _glide != null || _still) return;
    if (!MitlistAnimations.enabled(context)) {
      _still = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onSettled?.call();
      });
      return;
    }
    var pending = 0;
    void settled() {
      if (--pending == 0 && mounted) widget.onSettled?.call();
    }

    if (widget.grow) {
      pending++;
      _size = SpringMotion(vsync: this, spring: MitlistSprings.settle)
        ..to(1, speed: widget.speed).whenCompleteOrCancel(settled);
    }
    if (widget.from != null || widget.by != null) {
      pending++;
      _from = widget.from;
      _by = widget.by;
      _glide = SpringMotion(
        vsync: this,
        spring: MitlistSprings.settle,
        value: 1,
      )..to(0, speed: widget.speed).whenCompleteOrCancel(settled);
    }
    if (pending == 0) {
      _still = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onSettled?.call();
      });
    }
  }

  @override
  void dispose() {
    _size?.dispose();
    _glide?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget child = widget.child;
    final size = _size;
    if (size != null) {
      child = AnimatedBuilder(
        animation: size,
        builder: (context, child) {
          final t = size.value.clamp(0.0, 1.0);
          if (t >= 1 && !size.isMoving) return child!;
          return ClipRect(
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: t,
              child: Opacity(opacity: t, child: child),
            ),
          );
        },
        child: child,
      );
    }
    // Outside the clip of the growing room, so the words travel over the
    // lines between.
    final glide = _glide;
    if (glide != null) {
      child = _Glide(
        from: widget.from ?? _from,
        by: widget.by ?? _by,
        fadeIn: widget.fadeIn,
        travel: glide,
        child: child,
      );
    }
    return child;
  }
}

/// Paints its child shifted by the way still to travel from [from]
/// (global) or [by] (relative) to where it is laid out, [travel] (1 at the
/// start, 0 there); with [fadeIn], faint where it starts.
class _Glide extends SingleChildRenderObjectWidget {
  const _Glide({
    required this.from,
    required this.by,
    required this.fadeIn,
    required this.travel,
    super.child,
  });

  final Offset? from;
  final Offset? by;
  final bool fadeIn;
  final ValueListenable<double> travel;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGlide(from, by, fadeIn, travel);

  @override
  void updateRenderObject(BuildContext context, _RenderGlide renderObject) {
    renderObject
      ..from = from
      ..by = by
      ..fadeIn = fadeIn
      ..travel = travel;
  }
}

class _RenderGlide extends RenderProxyBox {
  _RenderGlide(this._from, this._by, this._fadeIn, this._travel);

  Offset? _from;
  set from(Offset? value) {
    if (value == _from) return;
    _from = value;
    _delta = null;
  }

  Offset? _by;
  set by(Offset? value) {
    if (value == _by) return;
    _by = value;
    _delta = null;
  }

  bool _fadeIn;
  set fadeIn(bool value) {
    if (value == _fadeIn) return;
    _fadeIn = value;
    _moved();
  }

  ValueListenable<double> _travel;
  set travel(ValueListenable<double> value) {
    if (identical(value, _travel)) return;
    if (attached) {
      _travel.removeListener(_moved);
      value.addListener(_moved);
    }
    _travel = value;
    _moved();
  }

  /// Fading in paints through an opacity layer, so the box composites only
  /// while it is on its way.
  bool get _fading => _fadeIn && _travel.value > 0;
  bool _wasFading = false;

  @override
  bool get alwaysNeedsCompositing => child != null && _fading;

  void _moved() {
    if (_fading != _wasFading) {
      _wasFading = _fading;
      markNeedsCompositingBitsUpdate();
    }
    markNeedsPaint();
  }

  /// From here to where it came from, measured on the first paint (after
  /// layout, so the place is known).
  Offset? _delta;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _travel.addListener(_moved);
    _wasFading = _fading;
  }

  @override
  void detach() {
    _travel.removeListener(_moved);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    final delta = _delta ??= _by ??
        (_from == null ? Offset.zero : _from! - localToGlobal(Offset.zero));
    final travel = _travel.value;
    final at = offset + delta * travel;
    final alpha = _fadeIn ? (1 - travel).clamp(0.0, 1.0) : 1.0;
    if (alpha >= 1) {
      context.paintChild(child, at);
    } else if (alpha > 0) {
      context.pushOpacity(at, (alpha * 255).round(), (context, offset) {
        context.paintChild(child, offset);
      });
    }
  }
}
