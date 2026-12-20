import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The app's haptic vocabulary: one meaning per call, so the same kind of
/// moment feels the same on every screen.
///
/// - [selection]: a choice among options changed (chip, tab, segment).
/// - [light]: a tap that did something small (tick off, step, open).
/// - [medium]: something with weight (delete, a drag picked up, a warning).
/// - [success]: a whole finished (plan 072's Closed tier): a rising two-beat
///   of its own, never the same as [medium].
/// - [failure]: something did not work, with no toast to say so.
/// - [penStroke]: a pen drawing a mark: a soft grain under the finger for
///   the stroke's length that ends in a tick as the pen lifts.
///
/// Screens do not call these directly: they go through the moment director
/// (lib/moments/moment_director.dart), which picks the haptic by tier
/// (test/structure/moments_haptics_test.dart). AppToast plays its own, so a
/// call site that shows a toast does not add one
/// (test/structure/one_haptic_per_toast_test.dart).
class Haptics {
  const Haptics._();

  /// The native patterns (Core Haptics on iOS, composed primitives on
  /// Android 11+). Answers false where there are none, and the plain
  /// haptic stands in.
  static const MethodChannel _native = MethodChannel('me.mitlist/haptics');

  /// Null until asked; false once the platform said it has no patterns.
  static bool? _hasNative;

  /// A choice among options changed: the lightest tick.
  static Future<void> selection() => HapticFeedback.selectionClick();

  /// A small action happened.
  static Future<void> light() => HapticFeedback.lightImpact();

  /// Something with weight happened.
  static Future<void> medium() => HapticFeedback.mediumImpact();

  /// A whole finished. The platform's own success where it has one (iOS's
  /// notification success, Android's confirm), else a light beat and a
  /// firmer one 90 ms later: rising, calm, and unlike [medium].
  static Future<void> success() async {
    if (await _call('success')) return;
    await HapticFeedback.lightImpact();
    await Future<void>.delayed(successGap);
    await HapticFeedback.mediumImpact();
  }

  /// The gap of the plain [success]'s two beats.
  @visibleForTesting
  static const Duration successGap = Duration(milliseconds: 90);

  /// Something did not work. A firm thud rather than the long system buzz,
  /// which reads as an alarm.
  static Future<void> failure() => HapticFeedback.heavyImpact();

  /// A pen stroke of [length]: answers true when the platform plays the
  /// pattern (its closing tick lands as the pen lifts). False means the
  /// caller plays [light] itself on the stroke's contact frame.
  static Future<bool> penStroke(Duration length, {double weight = 1}) =>
      _call('penStroke', {
        'durationMs': length.inMilliseconds,
        'intensity': weight.clamp(0.2, 1.0),
      });

  static Future<bool> _call(String method, [Object? arguments]) async {
    if (_hasNative == false || kIsWeb) return false;
    try {
      final played = await _native.invokeMethod<bool>(method, arguments);
      _hasNative = true;
      return played ?? false;
    } on MissingPluginException {
      _hasNative = false;
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Forgets what the platform answered (tests).
  @visibleForTesting
  static void resetNative() => _hasNative = null;
}
