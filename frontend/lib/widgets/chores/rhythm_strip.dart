import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../moments/ink.dart';
import '../../moments/line_ink.dart';
import '../../moments/pen.dart';
import '../../moments/pieces/ink_stroke.dart';
import '../../moments/pieces/re_ink.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../app_tap.dart';
import '../member_badge.dart';

/// Where the days lie on a chore's line: the past to the left of one upright
/// line that is today, on every row at the same place, the days ahead to its
/// right.
///
/// Yesterday and tomorrow stand clear of what is on today's line; from there
/// a day is a fixed step. A wide screen shows more of the past, up to the
/// five weeks the server tells.
@immutable
class RhythmScale {
  const RhythmScale._({
    required this.width,
    required this.today,
    required this.day,
    required this.back,
  });

  factory RhythmScale(double width) {
    final today = width - _ahead;
    final room = math.max(0.0, today - _clear - _edge);
    final day = math.max(_tightest, room / (_oldest - 1));
    return RhythmScale._(
      width: width,
      today: today,
      day: day,
      back: math.min(_oldest, (room / day).floor() + 1),
    );
  }

  /// The least a line needs to say anything.
  static const double minWidth = 172;

  static const double _ahead = 66;
  static const double _clear = 23;
  static const double _edge = 6;
  static const double _tightest = 6.4;
  static const double _aheadDay = 4.6;
  static const int _oldest = 34;

  final double width;

  /// Where today's line stands.
  final double today;

  /// How wide a day of the past is.
  final double day;

  /// How many days back the line reaches.
  final int back;

  /// Where a day lies: 0 today, -1 yesterday, 1 tomorrow.
  double at(int days) {
    if (days == 0) return today;
    if (days < 0) return today - _clear + (days + 1) * day;
    return today + _clear + (math.min(days, 7) - 1) * _aheadDay;
  }

  @override
  bool operator ==(Object other) =>
      other is RhythmScale && other.width == width;

  @override
  int get hashCode => width.hashCode;
}

/// One time a chore was done: how many days ago, in whose hand and ink.
typedef RhythmMark = ({int ago, String by, LineInk ink});

/// Whose turn stands at the end of a chore's line.
enum RhythmHolder {
  /// The reader's: an open ring in their ink, theirs to fill.
  me,

  /// A housemate's: their badge.
  someone,

  /// Whoever gets to it: a broken ring.
  anyone,

  /// There is no turn: done for good, or put away.
  nobody,
}

/// A chore's rhythm on one line (see [RhythmScale]): a pen stroke for each
/// time it was done, in the ink of whoever did it, and from the last one a
/// thread to the turn that is open now, which stands on today's line once
/// its day has come. The longer it has waited, the longer the thread; nothing
/// turns red.
///
/// Pressing the turn marks it done. The stroke is drawn on today's line, and
/// as the pen lifts the turn moves on to its next day, with whoever has it
/// then. An undo runs the same way back. Without motion both are simply so.
class RhythmStrip extends StatefulWidget {
  const RhythmStrip({
    super.key,
    required this.scale,
    required this.marks,
    required this.ahead,
    required this.holder,
    required this.ring,
    this.doneLabel = '',
    this.person,
    this.initials = '',
    this.roster = const [],
    this.onDone,
    this.own = false,
    this.moves = true,
    this.onMoved,
    this.height = MitlistSpacing.space11,
  });

  final RhythmScale scale;

  /// The times it was done, oldest first.
  final List<RhythmMark> marks;

  /// Days until the turn, zero or less once its day has come; null when it
  /// has no day.
  final int? ahead;
  final RhythmHolder holder;

  /// The reader's ink, for their ring.
  final Color ring;

  /// Whose badge stands there ([RhythmHolder.someone]).
  final String? person;
  final String initials;
  final Iterable<String> roster;

  /// What pressing the turn does, said: "Mark Dishes as done".
  final String doneLabel;
  final VoidCallback? onDone;

  /// The stroke being drawn is the reader's own: its haptic plays.
  final bool own;

  /// False lands a change without motion.
  final bool moves;

  /// The stroke is drawn and the turn has moved on.
  final VoidCallback? onMoved;
  final double height;

  @override
  State<RhythmStrip> createState() => _RhythmStripState();
}

class _RhythmStripState extends State<RhythmStrip>
    with TickerProviderStateMixin {
  /// Where the turn stands, as a distance from the strip's start.
  SpringMotion? _place;
  SpringMotion? _press;

  /// The turn as drawn: the one before, until the pen that did it lifts.
  late _Turn _turn = _Turn.of(widget);
  bool _writing = false;

  double get _rest => widget.scale.at(math.max(0, _turn.ahead ?? 0));

  @override
  void didUpdateWidget(RhythmStrip old) {
    super.didUpdateWidget(old);
    final next = _Turn.of(widget);
    if (old.scale != widget.scale) {
      _turn = next;
      _place?.jump(_rest);
      return;
    }
    final wrote = _today(widget.marks) > _today(old.marks);
    final moves = widget.moves && MitlistAnimations.enabled(context);
    if (!moves) {
      _writing = false;
      _turn = next;
      _place?.jump(_rest);
      if (wrote) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onMoved?.call();
        });
      }
      return;
    }
    if (wrote) {
      // The pen first; the turn moves on as it lifts.
      _writing = true;
      return;
    }
    if (_writing && _today(widget.marks) == _today(old.marks)) return;
    _writing = false;
    _moveTo(next);
  }

  static int _today(List<RhythmMark> marks) {
    var n = 0;
    for (var i = marks.length - 1; i >= 0 && marks[i].ago <= 0; i--) {
      n++;
    }
    return n;
  }

  void _moveTo(_Turn next) {
    if (next == _turn) return;
    final from = _place?.value ?? _rest;
    _turn = next;
    if ((_rest - from).abs() < 0.5) return;
    (_place ??= SpringMotion(
      vsync: this,
      spring: MitlistSprings.settle,
      value: from,
      tolerance: MitlistSprings.pixels,
    ))
        .to(_rest);
  }

  void _lifted() {
    if (!mounted || !_writing) return;
    setState(() {
      _writing = false;
      _moveTo(_Turn.of(widget));
    });
    widget.onMoved?.call();
  }

  void _down() {
    if (!MitlistAnimations.enabled(context)) return;
    final fresh = _press == null;
    (_press ??= SpringMotion(vsync: this, spring: MitlistSprings.snap)).to(1);
    if (fresh) setState(() {});
  }

  void _up() => _press?.to(0);

  /// The turn as a button, off while it is moving on.
  Widget _pressable(Widget turn) => widget.doneLabel.isEmpty
      ? turn
      : AppTap(
          label: widget.doneLabel,
          tooltip: widget.doneLabel,
          onTap: widget.onDone,
          onTapDown: (_) => _down(),
          onTapUp: (_) => _up(),
          onTapCancel: _up,
          child: turn,
        );

  @override
  void dispose() {
    _place?.dispose();
    _press?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final scale = widget.scale;
    final marks = widget.marks;
    final last = marks.lastOrNull;
    final reInk = ReInk.of(context);
    final place = _place;
    // Today's newest stroke is drawn by a pen of its own, so it can be
    // written and taken back; the others are simply there.
    final written = last != null && last.ago <= 0 ? last : null;
    // Done and due again on the same day: beside the turn, not under it.
    final beside = written != null && !_writing && (_turn.ahead ?? 1) <= 0;
    Widget turn = AnimatedSwitcher(
      duration: MitlistAnimations.resolve(context, MitlistAnimations.fast),
      child: _TurnCircle(
        key: ValueKey((_turn.holder, _turn.person, _turn.now)),
        holder: _turn.holder,
        now: _turn.now,
        ring: widget.ring,
        person: _turn.person,
        initials: _turn.initials,
        roster: widget.roster,
      ),
    );
    if (_press case final press?) {
      turn = AnimatedBuilder(
        animation: press,
        builder: (context, child) =>
            Transform.scale(scale: 1 - 0.12 * press.value, child: child),
        child: turn,
      );
    }
    const target = MitlistSpacing.space11;
    // The turn itself runs to the strip's end; what is pressed stays whole
    // inside it.
    Widget placed(double at) {
      final left = math.min(at - target / 2, scale.width - target);
      return Stack(
        children: [
          Positioned(
            left: left,
            top: (widget.height - target) / 2,
            width: target,
            height: target,
            child: _pressable(
              Transform.translate(
                offset: Offset(at - target / 2 - left, 0),
                child: Center(child: turn),
              ),
            ),
          ),
        ],
      );
    }

    return SizedBox(
      width: scale.width,
      height: widget.height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _RhythmPainter(
                scale: scale,
                marks: written == null
                    ? marks
                    : marks.sublist(0, marks.length - 1),
                from: _writing && marks.length > 1
                    ? marks[marks.length - 2].ago
                    : _writing
                        ? null
                        : last?.ago,
                turn: place ?? AlwaysStoppedAnimation(_rest),
                open: _turn.ahead != null,
                thread: scheme.outline,
                reInk: reInk,
                inks: reInk?.inks(Theme.of(context)),
              ),
            ),
          ),
          if (place == null)
            Positioned.fill(child: placed(_rest))
          else
            Positioned.fill(
              child: AnimatedBuilder(
                animation: place,
                builder: (context, _) => placed(place.value),
              ),
            ),
          Positioned(
            left: scale.today -
                _markSize.width / 2 -
                (beside ? MitlistSpacing.space4 : 0),
            top: (widget.height - _markSize.height) / 2,
            child: IgnorePointer(
              child: InkStroke(
                kind: StrokeKind.mark,
                drawn: written != null,
                hand: written?.ink.hand ?? InkHand.plain,
                ink: written?.ink.ink ?? scheme.outline,
                own: widget.own,
                animate: widget.moves,
                onLifted: _lifted,
                size: _markSize,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

const Size _markSize = Size(12, 24);

/// The open turn as a strip draws it.
@immutable
class _Turn {
  const _Turn(this.ahead, this.holder, this.person, this.initials);

  factory _Turn.of(RhythmStrip w) =>
      _Turn(w.ahead, w.holder, w.person, w.initials);

  final int? ahead;
  final RhythmHolder holder;
  final String? person;
  final String initials;

  bool get now => (ahead ?? 1) <= 0;

  @override
  bool operator ==(Object other) =>
      other is _Turn &&
      other.ahead == ahead &&
      other.holder == holder &&
      other.person == person &&
      other.initials == initials;

  @override
  int get hashCode => Object.hash(ahead, holder, person, initials);
}

/// The turn itself: a ring, a badge or a broken ring, larger once its day
/// has come.
class _TurnCircle extends StatelessWidget {
  const _TurnCircle({
    super.key,
    required this.holder,
    required this.now,
    required this.ring,
    required this.person,
    required this.initials,
    required this.roster,
  });

  final RhythmHolder holder;
  final bool now;
  final Color ring;
  final String? person;
  final String initials;
  final Iterable<String> roster;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final size = now ? MitlistSpacing.space7 : MitlistSpacing.space5;
    switch (holder) {
      case RhythmHolder.someone:
        return MemberBadge(
          userId: person ?? '',
          initials: now ? initials : initials.characters.take(1).toString(),
          roster: roster,
          size: size,
        );
      case RhythmHolder.me:
        return SizedBox.square(
          dimension: size,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surface,
              shape: BoxShape.circle,
              border: Border.all(color: ring, width: now ? 3 : 2),
            ),
          ),
        );
      case RhythmHolder.anyone:
        return SizedBox.square(
          dimension: size,
          child: CustomPaint(
            painter: _BrokenRing(scheme.outline, scheme.surface),
          ),
        );
      case RhythmHolder.nobody:
        return const SizedBox.shrink();
    }
  }
}

class _BrokenRing extends CustomPainter {
  const _BrokenRing(this.color, this.surface);

  final Color color;
  final Color surface;

  static const _dashes = 12;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 0.75;
    canvas.drawCircle(centre, radius, Paint()..color = surface);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final rect = Rect.fromCircle(center: centre, radius: radius);
    const step = 2 * math.pi / _dashes;
    for (var i = 0; i < _dashes; i++) {
      canvas.drawArc(rect, i * step, step * 0.55, false, paint);
    }
  }

  @override
  bool shouldRepaint(_BrokenRing old) =>
      old.color != color || old.surface != surface;
}

/// The strokes of the times before, and the thread from the last of them to
/// the turn.
class _RhythmPainter extends CustomPainter {
  _RhythmPainter({
    required this.scale,
    required this.marks,
    required this.from,
    required this.turn,
    required this.open,
    required this.thread,
    this.reInk,
    this.inks,
  }) : super(
          repaint:
              reInk == null ? turn : Listenable.merge([turn, reInk.progress]),
        );

  final RhythmScale scale;
  final List<RhythmMark> marks;

  /// How many days ago the thread starts; null when it was never done.
  final int? from;
  final ValueListenable<double> turn;

  /// Whether there is a turn for a thread to lead to.
  final bool open;
  final Color thread;
  final ReInk? reInk;
  final (Color, Color)? inks;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    if (open) {
      final paint = Paint()
        ..color = thread
        ..strokeWidth = 1;
      final to = turn.value;
      final since = from;
      if (since != null && since <= scale.back) {
        canvas.drawLine(Offset(scale.at(-since), y), Offset(to, y), paint);
      } else {
        // From before the line begins, or from nowhere: dots.
        for (var x = 1.0; x < to; x += 5) {
          canvas.drawLine(Offset(x, y), Offset(x + 1.5, y), paint);
        }
      }
    }
    int? day;
    var same = 0;
    for (final mark in marks) {
      if (mark.ago > scale.back) continue;
      same = mark.ago == day ? same + 1 : 0;
      day = mark.ago;
      final stroke = PenStroke.of(mark.ink.hand, StrokeKind.mark, _markSize);
      final merging = reInk != null && reInk!.coversHand(mark.ink.hand);
      final ink = merging ? reInk!.blend(inks!.$1, inks!.$2) : mark.ink.ink;
      canvas
        ..save()
        ..translate(
          scale.at(-mark.ago) - _markSize.width / 2 - same * 3,
          y - _markSize.height / 2,
        );
      InkStrokePainter.paintInk(canvas, stroke.whole, ink, ink.a);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_RhythmPainter old) =>
      old.scale != scale ||
      old.from != from ||
      old.turn != turn ||
      old.open != open ||
      old.thread != thread ||
      old.reInk != reInk ||
      !listEquals(old.marks, marks);
}

/// Today's line, upright through every row at the same place, so the rows
/// read as one picture. Painted behind [child], [end] from its trailing edge
/// where the strip ends.
class TodayLine extends StatelessWidget {
  const TodayLine({super.key, required this.scale, required this.child});

  final RhythmScale scale;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _TodayPainter(
          scale.width - scale.today,
          Theme.of(context).colorScheme.outline,
        ),
        child: child,
      );
}

class _TodayPainter extends CustomPainter {
  const _TodayPainter(this.end, this.color);

  final double end;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width - end;
    canvas.drawLine(
      Offset(x, 0),
      Offset(x, size.height),
      Paint()
        ..color = color
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_TodayPainter old) => old.end != end || old.color != color;
}
