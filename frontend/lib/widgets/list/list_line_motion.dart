import 'package:flutter/material.dart';

import '../../theme/animations.dart';

/// How a list line arrives and how it is pointed at.
///
/// A line that [enters] (just added, or just ticked into Checked off) grows
/// open from nothing where it lands, so the eye follows it there. A line
/// that [flashes] (the one a tap in the add line jumped to) wears a soft
/// accent wash that fades. With reduced motion a line simply appears, and
/// the wash comes and goes without fading.
///
/// [onAttach] and [onDetach] hand the screen the line's context, so it can
/// scroll the line into view.
class ListLineMotion extends StatefulWidget {
  const ListLineMotion({
    super.key,
    required this.itemId,
    required this.enters,
    required this.flashes,
    required this.onAttach,
    required this.onDetach,
    required this.onEntered,
    required this.child,
  });

  final String itemId;
  final bool enters;
  final bool flashes;
  final void Function(String itemId, BuildContext context) onAttach;
  final void Function(String itemId, BuildContext context) onDetach;
  final VoidCallback onEntered;
  final Widget child;

  @override
  State<ListLineMotion> createState() => _ListLineMotionState();
}

class _ListLineMotionState extends State<ListLineMotion>
    with SingleTickerProviderStateMixin {
  /// Only a line that entered keeps the size transition, so a resting line's
  /// tree never changes shape (which would rebuild the row's own state).
  AnimationController? _enter;

  @override
  void initState() {
    super.initState();
    widget.onAttach(widget.itemId, context);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.enters && _enter == null) {
      final reduceMotion = MediaQuery.of(context).disableAnimations;
      final controller = AnimationController(
        vsync: this,
        duration: reduceMotion ? Duration.zero : MitlistAnimations.medium,
      );
      _enter = controller;
      controller.forward().whenComplete(() {
        if (mounted) widget.onEntered();
      });
    }
  }

  @override
  void didUpdateWidget(ListLineMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.itemId != widget.itemId) {
      oldWidget.onDetach(oldWidget.itemId, context);
      widget.onAttach(widget.itemId, context);
    }
  }

  @override
  void dispose() {
    widget.onDetach(widget.itemId, context);
    _enter?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final wash = Theme.of(context).colorScheme.primary;
    final line = TweenAnimationBuilder<double>(
      tween: Tween<double>(end: widget.flashes ? 1 : 0),
      duration: reduceMotion
          ? Duration.zero
          : widget.flashes
              ? MitlistAnimations.fast
              : MitlistAnimations.slow,
      curve: MitlistAnimations.easeMove,
      builder: (context, t, child) => ColoredBox(
        key: const ValueKey('list-line-wash'),
        color: wash.withValues(alpha: 0.16 * t),
        child: child,
      ),
      child: widget.child,
    );
    final enter = _enter;
    if (enter == null) return line;
    return SizeTransition(
      sizeFactor: CurvedAnimation(
        parent: enter,
        curve: MitlistAnimations.easeEnter,
      ),
      alignment: Alignment.topCenter,
      child: FadeTransition(opacity: enter, child: line),
    );
  }
}
