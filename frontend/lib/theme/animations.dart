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

  // Staggered entrance — total window for a screen to settle.
  static const Duration entrance = Duration(milliseconds: 600);

  // Delay between each staggered element reveal.
  static const Duration staggerOffset = Duration(milliseconds: 150);

  // A list row arriving with its screen's first content: each row fades and
  // rises over [listItemEnter], the next one starts [listStagger] later, so a
  // screen of rows is readable in about a quarter second.
  static const Duration listItemEnter = Duration(milliseconds: 200);
  static const Duration listStagger = Duration(milliseconds: 30);

  // A screen's content replacing its skeleton or error, and back.
  static const Duration contentSwap = Duration(milliseconds: 200);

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
