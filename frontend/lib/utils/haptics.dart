import 'package:flutter/services.dart';

/// The app's haptic vocabulary: one meaning per call, so the same kind of
/// moment feels the same on every screen.
///
/// - [selection]: a choice among options changed (chip, tab, segment).
/// - [light]: a tap that did something small (tick off, step, open).
/// - [medium]: something with weight (delete, a drag picked up, a warning).
/// - [success]: a task finished with no toast to say so.
/// - [failure]: something did not work, with no toast to say so.
///
/// AppToast plays its own haptic (success: light, error: failure), so a call
/// site that shows a toast does not add one (test/structure/
/// one_haptic_per_toast_test.dart).
class Haptics {
  const Haptics._();

  /// A choice among options changed: the lightest tick.
  static Future<void> selection() => HapticFeedback.selectionClick();

  /// A small action happened.
  static Future<void> light() => HapticFeedback.lightImpact();

  /// Something with weight happened.
  static Future<void> medium() => HapticFeedback.mediumImpact();

  /// A task finished. Medium, not heavy: finishing is calm.
  static Future<void> success() => HapticFeedback.mediumImpact();

  /// Something did not work. A firm thud rather than the long system buzz,
  /// which reads as an alarm.
  static Future<void> failure() => HapticFeedback.heavyImpact();
}
