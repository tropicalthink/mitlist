import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../moments/pieces/settle_move.dart';
import '../../theme/animations.dart';

/// How a list line arrives and how it is pointed at.
///
/// A line that [enters] (just added, or just ticked into Checked off) grows
/// open where it lands on a spring ([SettleMove], plan 072) and, given
/// [from], its words travel there from where they were (the add line, its
/// old place): the eye follows it. A line the add line jumped to wears a
/// soft accent wash while [flash] names it ([flash] is the screen's one
/// notifier, so a wash rebuilds the washed line, never the screen). With
/// reduced motion a line simply appears, and the wash comes and goes
/// without fading.
///
/// [onAttach] and [onDetach] hand the screen the line's context, so it can
/// scroll the line into view.
class ListLineMotion extends StatefulWidget {
  const ListLineMotion({
    super.key,
    required this.itemId,
    required this.enters,
    required this.flash,
    required this.onAttach,
    required this.onDetach,
    required this.onEntered,
    required this.child,
    this.from,
    this.speed = 1,
  });

  final String itemId;
  final bool enters;
  final ValueListenable<String?> flash;
  final Offset? from;
  final double speed;
  final void Function(String itemId, BuildContext context) onAttach;
  final void Function(String itemId, BuildContext context) onDetach;
  final VoidCallback onEntered;
  final Widget child;

  @override
  State<ListLineMotion> createState() => _ListLineMotionState();
}

class _ListLineMotionState extends State<ListLineMotion> {
  /// Only a line that entered keeps the settle, so a resting line's tree
  /// never changes shape (which would rebuild the row's own state).
  late final bool _entering = widget.enters;

  @override
  void initState() {
    super.initState();
    widget.onAttach(widget.itemId, context);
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = MitlistAnimations.enabled(context);
    final wash = Theme.of(context).colorScheme.primary;
    final line = ValueListenableBuilder<String?>(
      valueListenable: widget.flash,
      builder: (context, flashed, child) {
        final flashes = flashed == widget.itemId;
        return TweenAnimationBuilder<double>(
          tween: Tween<double>(end: flashes ? 1 : 0),
          duration: !motion
              ? Duration.zero
              : flashes
                  ? MitlistAnimations.fast
                  : MitlistAnimations.slow,
          builder: (context, t, child) => ColoredBox(
            key: const ValueKey('list-line-wash'),
            color: wash.withValues(alpha: 0.16 * t),
            child: child,
          ),
          child: child,
        );
      },
      child: widget.child,
    );
    if (!_entering) return line;
    return SettleMove(
      from: widget.from,
      speed: widget.speed,
      onSettled: widget.onEntered,
      child: line,
    );
  }
}
