import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// A reorderable list that can go on from a line far away.
///
/// A list lays out every line between where it is and where it is sent, and a
/// line takes about a millisecond: a jump to the end of a 500-line list was a
/// frame of half a second. Told where the far line lies ([goOnFrom]), it
/// starts again from there and builds only what is on the screen.
class FarReorderableList extends SliverReorderableList {
  const FarReorderableList({
    super.key,
    required super.itemBuilder,
    required super.itemCount,
    super.onReorderItem,
  });

  @override
  SliverReorderableListState createState() => _FarReorderableListState();

  /// Makes the list under [context] start again at line [index], whose top
  /// lies [offset] below the list's own, in the next layout. False when it is
  /// not there to be told.
  static bool goOnFrom(BuildContext? context, int index, double offset) {
    final list = context?.findRenderObject();
    if (list is! _RenderFarList || !list.attached) return false;
    list.goOnFrom(index, offset);
    return true;
  }

  /// Where the list's own top lies in what its viewport scrolls over.
  static double? topOf(BuildContext? context) {
    final list = context?.findRenderObject();
    return list is _RenderFarList && list.geometry != null
        ? list.constraints.precedingScrollExtent
        : null;
  }
}

class _FarReorderableListState extends SliverReorderableListState {
  @override
  Widget build(BuildContext context) {
    final list = super.build(context) as SliverList;
    return _FarList(delegate: list.delegate);
  }
}

class _FarList extends SliverList {
  const _FarList({required super.delegate});

  @override
  RenderSliverList createRenderObject(BuildContext context) =>
      _RenderFarList(childManager: context as SliverMultiBoxAdaptorElement);
}

class _RenderFarList extends RenderSliverList {
  _RenderFarList({required super.childManager});

  ({int index, double offset})? _start;

  void goOnFrom(int index, double offset) {
    _start = (index: index, offset: offset);
    markNeedsLayout();
  }

  @override
  void performLayout() {
    if (_start != null && childCount > 0) collectGarbage(childCount, 0);
    super.performLayout();
    _start = null;
  }

  @override
  bool addInitialChild({int index = 0, double layoutOffset = 0}) {
    final start = _start;
    return start == null
        ? super.addInitialChild(index: index, layoutOffset: layoutOffset)
        : super.addInitialChild(index: start.index, layoutOffset: start.offset);
  }
}
