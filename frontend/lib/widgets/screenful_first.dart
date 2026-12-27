import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/widgets.dart';

/// Lets a scroll view draw what fits the screen first: in its first frame, and
/// in one after [ScreenfulFirstState.again], [builder] gets a cache extent of
/// nothing, and the rows a scroll view keeps ready beyond its edges come with
/// the frame after. They were a third of the slowest frame a long list has.
class ScreenfulFirst extends StatefulWidget {
  const ScreenfulFirst({super.key, required this.builder});

  /// Builds the scroll view with this
  /// `scrollCacheExtent`; null is its usual one.
  /// Make the slivers outside of it, so the second frame builds only the rows
  /// that are missing.
  final Widget Function(ScrollCacheExtent? cache) builder;

  @override
  State<ScreenfulFirst> createState() => ScreenfulFirstState();
}

class ScreenfulFirstState extends State<ScreenfulFirst> {
  bool _all = false;

  @override
  void initState() {
    super.initState();
    _thenAll();
  }

  /// The next frame shows another place altogether.
  void again() {
    if (!_all) return;
    setState(() => _all = false);
    _thenAll();
  }

  void _thenAll() => WidgetsBinding.instance.addPostFrameCallback((_) {
        // Called from one frame's end for the next: wait for that one.
        if (mounted) setState(() => _all = true);
      });

  @override
  Widget build(BuildContext context) =>
      widget.builder(_all ? null : const ScrollCacheExtent.pixels(0));
}
