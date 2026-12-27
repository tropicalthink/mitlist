import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A box at the top of a page that may grow or shrink on its own (a sentence
/// that rewrites itself): while it is scrolled out of sight, what the person
/// is reading below it stays where it is.
class SteadySliver extends SingleChildRenderObjectWidget {
  const SteadySliver({super.key, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => RenderSteadySliver();
}

class RenderSteadySliver extends RenderSliverToBoxAdapter {
  double? _height;

  @override
  void performLayout() {
    final before = _height;
    super.performLayout();
    final now = _height = child?.size.height ?? 0;
    if (before == null || before == now) return;
    if (constraints.scrollOffset < before || constraints.scrollOffset <= 0) {
      return;
    }
    geometry = SliverGeometry(scrollOffsetCorrection: now - before);
  }
}
