import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../theme/member_colors.dart';
import '../ink.dart';

/// "That was me" seen happening (plan 072, thread 9): a merged guest's marks
/// cloud from the guest's ink into the person's, like a drop in water, and
/// settle there.
///
/// Always in the tree above a feature's rows ([ReInkHost] keeps it there),
/// idle until a merge plays. While one plays, every mark in the person's or
/// the guest's hand ([InkStroke]) and every badge of either ([MemberBadge])
/// paints its colour from [progress] at paint time: nothing is rebuilt or
/// laid out per frame, and only those marks repaint.
class ReInk extends InheritedWidget {
  const ReInk({
    super.key,
    this.guestId,
    this.personId,
    this.roster = const [],
    this.progress = kAlwaysCompleteAnimation,
    required super.child,
  });

  /// The guest whose marks are the person's now, and the person.
  final String? guestId;
  final String? personId;

  /// Everyone who ever lived there (the colours' slots).
  final List<String> roster;

  /// 0: the guest's ink; 1: the person's.
  final ValueListenable<double> progress;

  bool get active => guestId != null && personId != null;

  /// The merge playing above [context], or null.
  static ReInk? of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<ReInk>();
    return scope != null && scope.active ? scope : null;
  }

  /// A mark in [hand] is one of the merged marks.
  bool coversHand(InkHand hand) =>
      active && (hand == InkHand.of(personId) || hand == InkHand.of(guestId));

  bool coversUser(String userId) =>
      active && (userId == personId || userId == guestId);

  /// How the ink clouds as it turns: a little thinner mid-way, whole again
  /// once it has settled.
  static double cloud(double t) =>
      1 - 0.3 * math.sin(math.pi * t.clamp(0.0, 1.0));

  /// The ink a merged mark is painted in now, between [from] (the guest's)
  /// and [to] (the person's).
  Color blend(Color from, Color to) {
    final t = progress.value.clamp(0.0, 1.0);
    final colour = Color.lerp(from, to, t)!;
    return colour.withValues(alpha: colour.a * cloud(t));
  }

  /// The guest's and the person's ink, as a pen writes them on [theme]'s
  /// surface.
  (Color, Color) inks(ThemeData theme) {
    final surface = theme.colorScheme.surface;
    return (
      InkColor.of(guestId!, theme.brightness, roster: roster, surface: surface),
      InkColor.of(personId!, theme.brightness,
          roster: roster, surface: surface),
    );
  }

  /// The guest's and the person's badge colours.
  (MemberColors, MemberColors) badges(Brightness brightness) => (
        MemberColors.of(guestId!, brightness, roster),
        MemberColors.of(personId!, brightness, roster),
      );

  @override
  bool updateShouldNotify(ReInk old) =>
      old.guestId != guestId ||
      old.personId != personId ||
      old.progress != progress ||
      !listEquals(old.roster, roster);
}
