import 'package:flutter/material.dart';

import '../../theme/animations.dart';
import 'brand_mark.dart';
import 'squirrel_act.dart';
import 'squirrel_player.dart';

/// The squirrel where it moves: the welcome screen, About, one long wait,
/// and nowhere else.
///
/// The still drawing stands from the first frame and nothing waits for the
/// rest. When the player and the act have arrived the moving one fades in
/// over it, the same size in the same place, and takes over; an act's first
/// frame is the mark's own pose. With reduced motion the drawing stays as it
/// is. To a screen reader it is decoration and says nothing.
///
/// [SquirrelAct.trick] plays once for each tap; the others loop.
class SquirrelMotion extends StatefulWidget {
  const SquirrelMotion({super.key, required this.act, required this.size});

  final SquirrelAct act;

  /// The still squirrel's width and height. The moving one keeps to it but
  /// needs a little room around: see [filmBox].
  final double size;

  /// Where an act's square frame lies when the squirrel in it is to cover
  /// the still one [size] big at the origin. The acts are drawn 1.7 times
  /// the mark's size in a 512 frame, the drawing's point (128.5, 124) at
  /// (256, 262): SCALE, SIZE, MID and SEAT in brand/tools/motion.mjs.
  static Rect filmBox(double size) {
    const frame = 512.0, scale = 1.7, drawing = 256.0;
    final side = size * frame / (drawing * scale);
    return Rect.fromLTWH(
      size * 128.5 / drawing - side * 256 / frame,
      size * 124 / drawing - side * 262 / frame,
      side,
      side,
    );
  }

  @override
  State<SquirrelMotion> createState() => _SquirrelMotionState();
}

class _SquirrelMotionState extends State<SquirrelMotion>
    with TickerProviderStateMixin {
  late final AnimationController _at;
  late final AnimationController _in;

  SquirrelFilm? _film;
  bool _asked = false;
  bool _moves = false;

  /// A tap that came before the trick could play.
  bool _owed = false;

  // Made here and not at their first use: where the film never came that would
  // be [dispose], where it is too late to ask for a ticker.
  @override
  void initState() {
    super.initState();
    _at = AnimationController(vsync: this);
    _in = AnimationController(vsync: this, duration: MitlistAnimations.micro)
      ..addStatusListener((_) => setState(() {}));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _moves = squirrelMoves && MitlistAnimations.enabled(context);
    if (!_moves) {
      _at.stop();
      _owed = false;
    } else if (!_asked) {
      _asked = true;
      loadSquirrelFilm(widget.act).then(_arrived, onError: (_) {});
    } else if (_film != null && widget.act.loops && !_at.isAnimating) {
      _at.repeat();
    }
  }

  void _arrived(SquirrelFilm film) {
    if (!mounted) return;
    _film = film;
    _at.duration = film.length;
    if (_moves) {
      if (widget.act.loops) {
        _at.repeat();
      } else if (_owed) {
        _at.forward(from: 0);
      }
    }
    _owed = false;
    _in.forward();
    setState(() {});
  }

  void _play() {
    if (!_moves || _at.isAnimating) return;
    if (_film == null) {
      _owed = true;
    } else {
      _at.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _at.dispose();
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final film = _moves ? _film : null;
    final box = SquirrelMotion.filmBox(widget.size);
    final squirrel = SizedBox.square(
      dimension: widget.size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (film == null || !_in.isCompleted)
            BrandSquirrel(size: widget.size),
          if (film != null)
            Positioned.fromRect(
              rect: box,
              // Its own layer: a frame of the act repaints the squirrel and
              // nothing of the page around it.
              child: RepaintBoundary(
                child: FadeTransition(opacity: _in, child: film.build(_at)),
              ),
            ),
        ],
      ),
    );
    return ExcludeSemantics(
      child: widget.act.loops
          ? squirrel
          // Decoration that answers a tap: nothing a screen reader or a
          // keyboard misses, so it is no button to them.
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _play,
              child: squirrel,
            ),
    );
  }
}
