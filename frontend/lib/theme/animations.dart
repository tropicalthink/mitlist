import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

class MitlistAnimations {
  // ---- Durations -----------------------------------------------------------

  static const Duration micro = Duration(milliseconds: 150);

  // A small state change in place: a chevron turning, a section folding, a
  // row resizing. Quicker than [medium] because nothing moves far.
  static const Duration fast = Duration(milliseconds: 200);
  static const Duration medium = Duration(milliseconds: 300);
  static const Duration slow = Duration(milliseconds: 500);
  static const Duration banner = Duration(milliseconds: 350);
  // Page push and pop on every platform (see page_transitions.dart), and the
  // auth flow's crossfade.
  static const Duration page = Duration(milliseconds: 200);
  static const Duration toast = Duration(milliseconds: 300);

  // Keep skeleton motion subtle and snappy; long shimmer cycles read as "slow".
  static const Duration skeleton = Duration(milliseconds: 900);

  // Check / toggle feedback — snappy but visible.
  static const Duration checkToggle = Duration(milliseconds: 250);

  // Ambient loop for breathing / floating idle animations.
  static const Duration breatheLoop = Duration(milliseconds: 2400);

  // One turn of the spinner's tail round its acorn (TURN in
  // brand/tools/spinner.mjs; test/widgets/brand/brand_spinner_test.dart
  // holds it to brand/motion/spinner.json).
  static const Duration spinnerTurn = Duration(milliseconds: 1250);

  // With reduced motion the spinner stands and breathes: fainter and back
  // in this time, as the kit's own does.
  static const Duration spinnerBreath = Duration(milliseconds: 1800);

  // A loading skeleton fades in over the last part of this only, so a load
  // that finishes sooner never flashes one.
  static const Duration skeletonReveal = Duration(milliseconds: 250);

  // The same for a page whose code is still on its way (web).
  static const Duration partReveal = Duration(milliseconds: 500);

  // The restore screen's logo and spinner, in over the last third only: a
  // session usually comes back before they would show.
  static const Duration restoreReveal = Duration(milliseconds: 600);

  // One pulse of a live dot (the pinwall board's presence marker).
  static const Duration livePulse = Duration(milliseconds: 1700);

  // Bottom-nav selection slab travelling between tabs. Long enough to read as
  // one object moving, short enough that the tap still feels instant.
  static const Duration navSlab = Duration(milliseconds: 200);

  // Incoming shell branch after a tab switch. Deliberately shorter than the
  // slab: the destination should arrive before the indicator finishes.
  static const Duration navBranch = Duration(milliseconds: 180);

  // Inline camera panel unfolding over the current screen. Slightly longer
  // than [page] so the expand reads as a surface opening, not a nav push.
  static const Duration cameraExpand = Duration(milliseconds: 380);

  // The checkmark a successful sign-in or sign-up shows before the app moves
  // on. Long enough to register, short enough not to hold the door.
  static const Duration authSuccessHold = Duration(milliseconds: 250);

  // A list row settling with its screen's first content: readable from the
  // first frame, it rises its last pixels over [listItemEnter], the next one
  // starting [listStagger] later, so a screen of rows is still in about 0.3 s.
  static const Duration listItemEnter = Duration(milliseconds: 180);
  static const Duration listStagger = Duration(milliseconds: 10);

  // Plan 072's ink: a fresh mark's wet rim dries over this (a fade), then
  // nothing runs.
  static const Duration inkDry = Duration(milliseconds: 600);

  // The last subtask of a chore is seen ticked for this long before the chore
  // itself is crossed off.
  static const Duration lastPart = Duration(milliseconds: 420);

  // A ticked line holds its place while the pen draws the tick and the
  // strike, then settles into the ticked group. Scaled by tempo.
  static const Duration inkSettleHold = Duration(milliseconds: 460);

  // Ticked lines fold away together once the list has not been touched for
  // this long: longer than the pause between two ticks of a quick shopper,
  // so no line moves while the next one is being aimed at.
  static const Duration inkFoldQuiet = Duration(milliseconds: 1200);

  // A housemate's first name beside their mark, for a moment.
  static const Duration inkArrivalName = Duration(milliseconds: 1800);

  // An acorn given in thanks, from the hand to its place: long enough to
  // follow with the eyes, over before the next thing is read.
  static const Duration throwAcross = Duration(milliseconds: 460);

  // "That was me" re-inks a guest's marks: the guest's ink holds this long
  // first, so the change is seen happening.
  static const Duration reInkHold = Duration(milliseconds: 500);

  // ---- Offsets -------------------------------------------------------------

  static const double fadeOffset = 10.0;
  static const double cardEnterOffset = 8.0;
  static const double toastOffset = 20.0;

  // Subtle vertical float for idle icons.
  static const double breatheAmplitude = 4.0;

  // ---- Easing curves — follow best practices: no bounce / elastic ----------

  // Smooth deceleration — element settles into place.
  static const Cubic easeEnter = Cubic(0.25, 1.0, 0.5, 1.0);

  // Quick exit — faster than entrance (≈ 75 %).
  static const Cubic easeExit = Cubic(0.4, 0.0, 0.2, 1.0);

  // Something already on screen changing shape or place (expand, collapse,
  // rotate, resize): starts promptly, settles softly.
  static const Cubic easeMove = Cubic(0.2, 0.0, 0.0, 1.0);

  // Gentle sine-like wave for ambient looping (breathe / float).
  static const Cubic easeBreathe = Cubic(0.37, 0.0, 0.63, 1.0);

  // ---- Reduced motion -------------------------------------------------------

  /// [duration], or zero when the person turned animations off
  /// ([MediaQueryData.disableAnimations]). Every timed motion goes through
  /// this, so reduced motion is one rule instead of a habit at each site.
  static Duration resolve(BuildContext context, Duration duration) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false
          ? Duration.zero
          : duration;

  /// Whether motion should play at all here: false when the person turned
  /// animations off.
  static bool enabled(BuildContext context) =>
      !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
}

/// Springs for everything that moves (plan 072, law 5): position, scale,
/// rotation and a pen's progress run on spring simulations, never on a
/// duration and an easing curve. Durations and curves stay for fades.
///
/// Each is a mass, a stiffness and a damping. All four are a little under
/// critically damped, so a thing lands with the faintest give and never
/// bounces.
abstract final class MitlistSprings {
  /// A pen's progress along a stroke: quick off the mark, slowing as it
  /// lifts. Ratio 0.86, settles in about 330 ms.
  static const SpringDescription ink =
      SpringDescription(mass: 1, stiffness: 340, damping: 32);

  /// A line gliding to a new place (a tick settling, an add landing).
  /// Ratio 0.82, about 450 ms with the faintest give at the end.
  static const SpringDescription settle =
      SpringDescription(mass: 1, stiffness: 210, damping: 24);

  /// Small things answering the finger (a box, a chip). Ratio 0.9, about
  /// 180 ms.
  static const SpringDescription snap =
      SpringDescription(mass: 1, stiffness: 900, damping: 54);

  /// One digit of a figure rolling to its place. Ratio 0.85, about 520 ms.
  static const SpringDescription roll =
      SpringDescription(mass: 1, stiffness: 160, damping: 21.5);

  /// One ink clouding into another ("That was me"): slow enough to be seen,
  /// like a drop spreading in water. Ratio 0.9, about 1.1 s.
  static const SpringDescription reInk =
      SpringDescription(mass: 1, stiffness: 60, damping: 14);

  /// [spring] played [speed] times faster (tempo, law 4): stiffness grows
  /// with the square and damping with the speed, so the damping ratio, and
  /// with it the feel, stays the same.
  static SpringDescription tempo(SpringDescription spring, double speed) {
    if (speed == 1) return spring;
    return SpringDescription(
      mass: spring.mass,
      stiffness: spring.stiffness * speed * speed,
      damping: spring.damping * speed,
    );
  }

  /// Where a spring counts as at rest: a thousandth of the way, for
  /// progress values from 0 to 1; [pixels] for distances.
  static const Tolerance progress = Tolerance(distance: 0.001, velocity: 0.01);
  static const Tolerance pixels = Tolerance(distance: 0.25, velocity: 1);
}

/// A spring as a [Curve], for the APIs that take a duration and a curve
/// (a scroll's animateTo, an AnimatedSize, an AnimatedRotation): the spring
/// played from rest at 0 to 1 over [duration] (its settle time, see
/// [SpringCurve.settleTime]). No velocity hand-off; prefer [SpringMotion]
/// where the value can be driven directly.
class SpringCurve extends Curve {
  const SpringCurve(this.spring);

  final SpringDescription spring;

  /// How long [spring] takes to come to rest from 0 to 1, to 1 ms.
  static Duration settleTime(SpringDescription spring) {
    final key = (spring.mass, spring.stiffness, spring.damping);
    return _settle[key] ??= () {
      final sim =
          SpringSimulation(spring, 0, 1, 0, tolerance: MitlistSprings.progress);
      var ms = 1;
      while (ms < 3000 && !sim.isDone(ms / 1000)) {
        ms++;
      }
      return Duration(milliseconds: ms);
    }();
  }

  static final Map<(double, double, double), Duration> _settle = {};

  @override
  double transformInternal(double t) {
    final seconds = settleTime(spring).inMicroseconds / 1e6;
    return SpringSimulation(spring, 0, 1, 0, tolerance: MitlistSprings.progress)
        .x(t * seconds);
  }
}

/// One value moved by a spring, with velocity hand-off and retargeting:
/// [to] while it is moving starts the new spring from where the value is,
/// at the speed it has, instead of restarting; [fling] hands over the
/// finger's speed. With motion off ([MitlistAnimations.enabled]) the value
/// jumps.
///
/// At rest it holds no ticker and costs nothing.
class SpringMotion extends ChangeNotifier implements ValueListenable<double> {
  SpringMotion({
    required TickerProvider vsync,
    required this.spring,
    double value = 0,
    this.tolerance = MitlistSprings.progress,
  }) : _controller = AnimationController.unbounded(
          vsync: vsync,
          value: value,
        ) {
    _controller.addListener(notifyListeners);
  }

  final AnimationController _controller;
  SpringDescription spring;
  final Tolerance tolerance;

  @override
  double get value => _controller.value;

  /// The current speed, in value units per second.
  double get velocity => _controller.velocity;

  bool get isMoving => _controller.isAnimating;

  /// The value the spring is heading for.
  double get target => _target ?? _controller.value;
  double? _target;

  /// Springs to [target]. [velocity] overrides the speed it has now (a
  /// fling); [speed] plays the spring faster (tempo). Completes when the
  /// value settles, or when another [to] or [jump] takes over.
  TickerFuture to(
    double target, {
    double? velocity,
    double speed = 1,
    bool animate = true,
  }) {
    _target = target;
    if (!animate) {
      jump(target);
      return TickerFuture.complete();
    }
    final simulation = SpringSimulation(
      MitlistSprings.tempo(spring, speed),
      _controller.value,
      target,
      velocity ?? _controller.velocity,
      tolerance: tolerance,
    );
    final run = _controller.animateWith(simulation);
    // A spring settles within its tolerance, a hair short of the target
    // (0.99996): land on it exactly, so a finished motion reads as done.
    run.then((_) {
      if (!_disposed && _target == target && !_controller.isAnimating) {
        _controller.value = target;
      }
    });
    return run;
  }

  /// Sets the value at once and stops any motion.
  void jump(double value) {
    _target = value;
    _controller.stop();
    _controller.value = value;
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _controller.dispose();
    super.dispose();
  }
}
