import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

/// What the Chores tab teaches, each once and only when it helps, per person
/// on this device. Nothing it says stays on the screen (D-124).
abstract final class ChoreHints {
  /// "Tap it when it's done." stands for at most this many visits.
  static const int visits = 3;

  static String _tapKey(String me) => 'chore_tap_hint:$me';
  static String _dragKey(String me) => 'chore_drag_tip:$me';

  /// Whether [me] is still told on this visit how a chore is crossed off.
  static bool showsTap(SharedPreferences prefs, String me) =>
      (prefs.getInt(_tapKey(me)) ?? 0) < visits;

  /// It stood there for a visit.
  static void tapShown(SharedPreferences prefs, String me) => unawaited(
      prefs.setInt(_tapKey(me), (prefs.getInt(_tapKey(me)) ?? 0) + 1));

  /// They crossed one off.
  static void tapKnown(SharedPreferences prefs, String me) {
    if (showsTap(prefs, me)) unawaited(prefs.setInt(_tapKey(me), visits));
  }

  /// Whether [me] is told, this once, that a chore can be dragged onto
  /// somebody.
  static bool takeDrag(SharedPreferences prefs, String me) {
    if (prefs.getBool(_dragKey(me)) ?? false) return false;
    dragKnown(prefs, me);
    return true;
  }

  /// They were told, or did it.
  static void dragKnown(SharedPreferences prefs, String me) =>
      unawaited(prefs.setBool(_dragKey(me), true));
}
