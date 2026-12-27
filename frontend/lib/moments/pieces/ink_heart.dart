import 'package:flutter/material.dart';

import '../line_ink.dart';
import '../pen.dart';
import 'ink_stroke.dart';

/// A small heart drawn with somebody's pen: thanks. Drawn as it appears
/// when [writes], there from the start otherwise.
class InkHeart extends StatefulWidget {
  const InkHeart({
    super.key,
    required this.ink,
    this.writes = false,
    this.delay = Duration.zero,
    this.size = 22,
  });

  final LineInk ink;
  final bool writes;
  final Duration delay;
  final double size;

  @override
  State<InkHeart> createState() => _InkHeartState();
}

class _InkHeartState extends State<InkHeart> {
  late bool _drawn = !widget.writes;

  @override
  void initState() {
    super.initState();
    if (_drawn) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _drawn = true);
    });
  }

  @override
  Widget build(BuildContext context) => InkStroke(
        kind: StrokeKind.heart,
        drawn: _drawn,
        hand: widget.ink.hand,
        ink: widget.ink.ink,
        own: widget.ink.own,
        speed: 0.8,
        delay: widget.delay,
        size: Size(widget.size * 24 / 22, widget.size),
      );
}
