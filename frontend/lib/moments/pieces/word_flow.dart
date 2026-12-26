import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../theme/animations.dart';

/// How the lines of one paragraph of a [WordFlow] are set.
@immutable
class FlowLine {
  const FlowLine({
    required this.height,
    required this.space,
    this.before = 0,
  });

  /// The height of a line of its words.
  final double height;

  /// Between two words.
  final double space;

  /// Above the paragraph, unless it is the first.
  final double before;

  @override
  bool operator ==(Object other) =>
      other is FlowLine &&
      other.height == height &&
      other.space == space &&
      other.before == before;

  @override
  int get hashCode => Object.hash(height, space, before);
}

/// Where a child of a [WordFlow] goes.
enum FlowPlace {
  /// In the line, after a space, on the next one where it does not fit.
  word,

  /// Right behind the word before it, never apart from it.
  tail,

  /// Under its paragraph, as wide as the page.
  under,

  /// Behind the whole paragraph (what a screen reader hears of it).
  behind,
}

/// Sentences laid out word by word, that rewrite themselves (plan 072, law
/// 5): when [version] changes, a child with the same key glides from where
/// it stands to its new place, also from one sentence into another, and what
/// is new comes up in its place, one word after the other.
///
/// Every child needs a key and a [FlowBit]. Only the picture travels: a
/// child is laid out, and touched, at its new place from the first frame.
class WordFlow extends StatefulWidget {
  const WordFlow({
    super.key,
    required this.version,
    required this.lines,
    required this.children,
    this.from = const {},
    this.over,
    this.overColor,
  });

  /// What the words say: a new one is a rewrite. Anything else that moves
  /// the words (another width, larger text) moves them at once.
  final Object version;
  final List<FlowLine> lines;
  final List<Widget> children;

  /// Where a child comes from, in global coordinates, when that is not
  /// where it stood: a name dropped into another sentence.
  final Map<Key, Offset> from;

  /// The paragraph something is held over, outlined in [overColor].
  final int? over;
  final Color? overColor;

  @override
  State<WordFlow> createState() => WordFlowState();
}

class WordFlowState extends State<WordFlow>
    with SingleTickerProviderStateMixin {
  /// The rewrite's time, in milliseconds.
  late final _time = AnimationController.unbounded(vsync: this, value: _all);
  final _flow = GlobalKey();

  static const double _all = RenderWordFlow.whole;

  RenderWordFlow? get _render =>
      _flow.currentContext?.findRenderObject() as RenderWordFlow?;

  /// The room of each paragraph, in global coordinates.
  List<Rect> get paragraphs {
    final render = _render;
    if (render == null || !render.attached) return const [];
    final origin = render.localToGlobal(Offset.zero);
    return [for (final room in render.rooms) room.shift(origin)];
  }

  @override
  void didUpdateWidget(WordFlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.version == widget.version) return;
    if (!MitlistAnimations.enabled(context)) {
      _time.value = _all;
      return;
    }
    // Where everything stands now, before it is laid out anew.
    _render?.hold(widget.from);
    _time
      ..value = 0
      ..animateTo(_all, duration: RenderWordFlow.time);
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _WordFlow(
        key: _flow,
        time: _time,
        lines: widget.lines,
        over: widget.over,
        overColor: widget.overColor ?? Theme.of(context).colorScheme.outline,
        children: widget.children,
      );
}

class _WordFlow extends MultiChildRenderObjectWidget {
  const _WordFlow({
    super.key,
    required this.time,
    required this.lines,
    required this.over,
    required this.overColor,
    required super.children,
  });

  final Animation<double> time;
  final List<FlowLine> lines;
  final int? over;
  final Color overColor;

  @override
  RenderWordFlow createRenderObject(BuildContext context) => RenderWordFlow(
        time: time,
        lines: lines,
        over: over,
        overColor: overColor,
      );

  @override
  void updateRenderObject(BuildContext context, RenderWordFlow renderObject) {
    renderObject
      ..lines = lines
      ..over = over
      ..overColor = overColor;
  }
}

/// Where one child of a [WordFlow] belongs.
class FlowBit extends ParentDataWidget<FlowParentData> {
  const FlowBit({
    required Key key,
    required this.paragraph,
    this.place = FlowPlace.word,
    this.lines = 1,
    this.lastEnd,
    this.gap = 0,
    this.shown = true,
    required super.child,
  })  : id = key,
        super(key: key);

  final Key id;
  final int paragraph;
  final FlowPlace place;

  /// How many lines a child has of its own: with more than one it starts on a
  /// line of its own, and the lines keep the sentence's distance above and
  /// below.
  final int lines;

  /// Where the last of them ends: the sentence goes on behind it.
  final double? lastEnd;

  /// Above a child that goes [FlowPlace.under]; before one that is a tail.
  final double gap;

  /// False keeps its room and paints nothing: its picture is being carried.
  final bool shown;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as FlowParentData;
    final parent = renderObject.parent;
    if (data.id != id ||
        data.paragraph != paragraph ||
        data.place != place ||
        data.lines != lines ||
        data.lastEnd != lastEnd ||
        data.gap != gap) {
      data
        ..id = id
        ..paragraph = paragraph
        ..place = place
        ..lines = lines
        ..lastEnd = lastEnd
        ..gap = gap;
      if (parent is RenderObject) parent.markNeedsLayout();
    }
    if (data.shown != shown) {
      data.shown = shown;
      if (parent is RenderObject) parent.markNeedsPaint();
    }
  }

  @override
  Type get debugTypicalAncestorWidgetClass => WordFlow;
}

class FlowParentData extends ContainerBoxParentData<RenderBox> {
  Key? id;
  int paragraph = 0;
  FlowPlace place = FlowPlace.word;
  int lines = 1;
  double? lastEnd;
  double gap = 0;
  bool shown = true;

  /// Where its picture was when the words were rewritten; null for one that
  /// was not there.
  Offset? held;

  /// How much of it was to be seen then.
  double heldShown = 1;

  /// Its turn among what is new, or null.
  int? fresh;
}

class RenderWordFlow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, FlowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, FlowParentData> {
  RenderWordFlow({
    required Animation<double> time,
    required List<FlowLine> lines,
    required int? over,
    required Color overColor,
  })  : _time = time,
        _lines = lines,
        _over = over,
        _overColor = overColor;

  /// A word that stays glides on this spring, for as long as it takes,
  static const _spring = SpringCurve(MitlistSprings.settle);
  static final double glide =
      SpringCurve.settleTime(MitlistSprings.settle).inMilliseconds.toDouble();

  /// a new one rises this long, one [step] after the other from [rest] on,
  static const double rise = 260;
  static const double step = 34;
  static const double rest = 90;

  /// as far as this many: then they come together.
  static const int steps = 12;
  static const double whole = rest + steps * step + rise;
  static const time = Duration(milliseconds: whole ~/ 1);

  /// How far below its place a new word starts.
  static const double below = 6;

  final Animation<double> _time;

  List<FlowLine> _lines;
  set lines(List<FlowLine> value) {
    if (listEquals(value, _lines)) return;
    _lines = value;
    markNeedsLayout();
  }

  /// Where what comes from elsewhere starts, seen from here.
  Map<Key, Offset> _from = const {};

  int? _over;
  set over(int? value) {
    if (value == _over) return;
    _over = value;
    markNeedsPaint();
  }

  Color _overColor;
  set overColor(Color value) {
    if (value == _overColor) return;
    _overColor = value;
    markNeedsPaint();
  }

  /// The room of each paragraph's words.
  List<Rect> rooms = const [];

  /// The words are being rewritten: the next layout says who is new.
  bool _rewriting = false;
  bool _moving = false;

  bool get _onTheWay => _time.value < whole;

  /// Keeps where everything stands, for the glide to its next place; what
  /// [from] names starts there instead (in global coordinates).
  void hold(Map<Key, Offset> from) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = _dataOf(child);
      data
        ..heldShown = _shown(data)
        ..held = data.offset + _shift(data)
        ..fresh = null;
    }
    _from = {
      for (final MapEntry(:key, :value) in from.entries)
        key: globalToLocal(value),
    };
    _rewriting = true;
  }

  static FlowParentData _dataOf(RenderBox child) =>
      child.parentData! as FlowParentData;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! FlowParentData) {
      child.parentData = FlowParentData();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _time.addListener(_tick);
    _moving = _onTheWay;
  }

  @override
  void detach() {
    _time.removeListener(_tick);
    super.detach();
  }

  void _tick() {
    if (_onTheWay != _moving) {
      _moving = _onTheWay;
      markNeedsCompositingBitsUpdate();
    }
    markNeedsPaint();
  }

  /// What comes up is painted through an opacity layer while it does.
  @override
  bool get alwaysNeedsCompositing => _moving;

  // ---- Layout ----------------------------------------------------------------

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final rooms = <Rect>[];
    var top = 0.0;
    var child = firstChild;
    while (child != null) {
      final paragraph = _dataOf(child).paragraph;
      final set = _lines[paragraph];
      if (rooms.isNotEmpty) top += set.before;
      final start = top;
      var x = 0.0;
      var y = top;
      RenderBox? behind;
      final under = <RenderBox>[];
      while (child != null && _dataOf(child).paragraph == paragraph) {
        final data = _dataOf(child);
        if (data.place == FlowPlace.behind) {
          behind = child;
        } else if (data.place == FlowPlace.under) {
          under.add(child);
        } else {
          child.layout(BoxConstraints(maxWidth: width), parentUsesSize: true);
          final tail = data.place == FlowPlace.tail;
          if (!tail && x > 0) x += set.space;
          final tall = data.lines > 1 || child.size.height > set.height * 1.5;
          final lead = tall
              ? math.max(0.0, (set.height - child.size.height / data.lines) / 2)
              : 0.0;
          if (!tail &&
              x > 0 &&
              (tall || x + child.size.width + _tailsOf(child, width) > width)) {
            x = 0;
            y += set.height;
          }
          data.offset = Offset(
            x + (tail ? data.gap : 0),
            tall ? y + lead : y + (set.height - child.size.height) / 2,
          );
          if (tall) {
            y += child.size.height + 2 * lead - set.height;
            x = data.lastEnd ?? child.size.width;
          } else {
            x = data.offset.dx + child.size.width;
          }
        }
        child = childAfter(child);
      }
      top = x == 0 && y == start ? start : y + set.height;
      final room = Rect.fromLTRB(0, start, width, top);
      while (rooms.length < paragraph) {
        rooms.add(Rect.fromLTRB(0, start, 0, start));
      }
      rooms.add(room);
      if (behind != null) {
        behind.layout(BoxConstraints.tight(room.size));
        _dataOf(behind).offset = room.topLeft;
      }
      for (final box in under) {
        final data = _dataOf(box);
        top += data.gap;
        box.layout(BoxConstraints(minWidth: width, maxWidth: width),
            parentUsesSize: true);
        data.offset = Offset(0, top);
        top += box.size.height;
      }
    }
    this.rooms = rooms;
    size = constraints.constrain(Size(width, top));
    if (_rewriting) _sortOut();
  }

  /// The room of what hangs on [word] and must stay beside it.
  double _tailsOf(RenderBox word, double width) {
    var room = 0.0;
    var next = childAfter(word);
    while (next != null && _dataOf(next).place == FlowPlace.tail) {
      next.layout(BoxConstraints(maxWidth: width), parentUsesSize: true);
      room += next.size.width + _dataOf(next).gap;
      next = childAfter(next);
    }
    return room;
  }

  /// Who stays and who is new, in the order they are read.
  void _sortOut() {
    _rewriting = false;
    var fresh = 0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = _dataOf(child);
      if (_from[data.id] case final from?) {
        data
          ..held = from
          ..heldShown = 1
          ..fresh = null;
      } else if (data.held == null) {
        data.fresh = data.place == FlowPlace.behind
            ? null
            : math.min(steps, data.place == FlowPlace.tail ? fresh : fresh++);
      }
    }
  }

  // ---- Paint -----------------------------------------------------------------

  /// From where [data]'s child is laid out to where its picture is now.
  Offset _shift(FlowParentData data) {
    final now = _time.value;
    final held = data.held;
    if (held == null) return Offset(0, below * (1 - _shown(data)));
    if (now >= glide) return Offset.zero;
    final left = 1 - _spring.transform(now / glide);
    return (held - data.offset) * left;
  }

  double _shown(FlowParentData data) {
    if (data.held != null) {
      if (data.heldShown >= 1) return 1;
      final t = (_time.value / rise).clamp(0.0, 1.0);
      return data.heldShown + (1 - data.heldShown) * t;
    }
    final turn = data.fresh;
    if (turn == null) return 1;
    final t = ((_time.value - rest - turn * step) / rise).clamp(0.0, 1.0);
    return Curves.easeOut.transform(t);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_over case final over? when over < rooms.length) {
      _paintOver(context.canvas, rooms[over].shift(offset));
    }
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = _dataOf(child);
      if (!data.shown) continue;
      if (!_onTheWay) {
        context.paintChild(child, offset + data.offset);
        continue;
      }
      final shown = _shown(data);
      final at = offset + data.offset + _shift(data);
      if (shown >= 1) {
        context.paintChild(child, at);
      } else if (shown > 0) {
        final picture = child;
        context.pushOpacity(at, (shown * 255).round(),
            (context, offset) => context.paintChild(picture, offset));
      }
    }
  }

  /// Where the picture of the child called [id] is now, seen from here, and
  /// how much of it can be seen.
  @visibleForTesting
  (Offset, double) pictureOf(Key id) {
    var child = firstChild;
    while (child != null && _dataOf(child).id != id) {
      child = childAfter(child);
    }
    final data = _dataOf(child!);
    return (data.offset + _shift(data), _shown(data));
  }

  void _paintOver(Canvas canvas, Rect room) {
    final box = room.inflate(1).expandToInclude(
        Rect.fromLTRB(room.left - 8, room.top, room.right + 8, room.bottom));
    final line = Paint()
      ..color = _overColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    const dash = 5.0;
    void run(Offset a, Offset b) {
      final length = (b - a).distance;
      final way = (b - a) / length;
      for (var at = 0.0; at < length; at += dash * 2) {
        canvas.drawLine(
            a + way * at, a + way * math.min(at + dash, length), line);
      }
    }

    run(box.topLeft, box.topRight);
    run(box.topRight, box.bottomRight);
    run(box.bottomRight, box.bottomLeft);
    run(box.bottomLeft, box.topLeft);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
