import 'package:flutter/material.dart';

import '../../theme/animations.dart';

/// Folds its child's height away on the [MitlistSprings.settle] spring when
/// [collapsed] turns on (a ticked line leaving the open items, plan 072),
/// then reports [onCollapsed] so the parent can re-section the item without
/// a visible jump. At rest it is a transparent passthrough: no ticker.
class SettleCollapse extends StatefulWidget {
  const SettleCollapse({
    super.key,
    required this.collapsed,
    required this.onCollapsed,
    required this.child,
  });

  final bool collapsed;
  final VoidCallback onCollapsed;
  final Widget child;

  @override
  State<SettleCollapse> createState() => _SettleCollapseState();
}

class _SettleCollapseState extends State<SettleCollapse>
    with TickerProviderStateMixin {
  SpringMotion? _open;

  @override
  void initState() {
    super.initState();
    if (widget.collapsed) _collapse();
  }

  @override
  void didUpdateWidget(SettleCollapse old) {
    super.didUpdateWidget(old);
    if (widget.collapsed && !old.collapsed) _collapse();
    if (!widget.collapsed && old.collapsed) {
      _open?.jump(1);
      setState(() {});
    }
  }

  void _collapse() {
    if (!MitlistAnimations.enabled(context)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.collapsed) widget.onCollapsed();
      });
      return;
    }
    final open = _open ??= SpringMotion(
      vsync: this,
      spring: MitlistSprings.snap,
      value: 1,
    );
    // Exits are quicker than entrances: the snap spring, from where it is.
    open.to(0).whenComplete(() {
      if (mounted && widget.collapsed) widget.onCollapsed();
    });
  }

  @override
  void dispose() {
    _open?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final open = _open;
    if (open == null) return widget.child;
    return AnimatedBuilder(
      animation: open,
      builder: (context, child) {
        final t = open.value.clamp(0.0, 1.0);
        if (t >= 1 && !open.isMoving) return child!;
        return ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: t,
            child: Opacity(opacity: t, child: child),
          ),
        );
      },
      child: widget.child,
    );
  }
}
