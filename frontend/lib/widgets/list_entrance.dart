import 'package:flutter/widgets.dart';

import '../theme/animations.dart';

/// A row of a list settling into place with its screen's first content: it
/// rises the last few pixels over [MitlistAnimations.listItemEnter], starting
/// [MitlistAnimations.listStagger] after the row above it.
///
/// It can be read and pressed from its first frame: what is on the device is
/// never kept from the person by an animation, so nothing here fades in.
///
/// Only the first [maxAnimatedItems] rows take part; the rest are below the
/// fold anyway. A row built while its list is scrolled (a lazy list bringing
/// rows back as the person scrolls up) appears at once: the entrance belongs
/// to the screen's first paint, not to scrolling. Skipped with reduced motion.
class ListEntrance extends StatefulWidget {
  static const int maxAnimatedItems = 12;

  final int index;
  final Widget child;

  const ListEntrance({super.key, required this.index, required this.child});

  @override
  State<ListEntrance> createState() => _ListEntranceState();
}

class _ListEntranceState extends State<ListEntrance>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  Animation<Offset>? _slide;

  bool _shouldAnimate() {
    if (widget.index >= ListEntrance.maxAnimatedItems) return false;
    if (!MitlistAnimations.enabled(context)) return false;
    final position = Scrollable.maybeOf(context)?.position;
    if (position != null &&
        position.hasPixels &&
        position.hasContentDimensions &&
        position.pixels > position.minScrollExtent) {
      return false;
    }
    return true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null || !_shouldAnimate()) return;
    final delay = MitlistAnimations.listStagger * widget.index;
    final total = delay + MitlistAnimations.listItemEnter;
    final controller = AnimationController(vsync: this, duration: total);
    final curved = CurvedAnimation(
      parent: controller,
      curve: Interval(
        delay.inMicroseconds / total.inMicroseconds,
        1.0,
        curve: MitlistAnimations.easeEnter,
      ),
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.04),
      end: Offset.zero,
    ).animate(curved);
    _controller = controller..forward();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The wrapper stays once a row has it, so a rebuild after the entrance
    // never swaps the row's subtree (and its state) for a new one.
    if (_controller == null) return widget.child;
    return SlideTransition(position: _slide!, child: widget.child);
  }
}
