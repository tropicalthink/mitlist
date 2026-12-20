import 'package:flutter/material.dart';

import 'ink.dart';

/// How one list line's marks are drawn: whose hand and ink, whether the
/// change is the person's own (its haptic plays), at what tempo, and, for a
/// housemate's tick arriving now, the name shown beside it.
@immutable
class LineInk {
  const LineInk({
    required this.hand,
    required this.ink,
    this.own = false,
    this.animate = true,
    this.speed = 1,
    this.arrivalName,
    this.announcement,
  });

  final InkHand hand;
  final Color ink;
  final bool own;

  /// False lands a change without motion (a burst, Check all).
  final bool animate;
  final double speed;
  final String? arrivalName;
  final String? announcement;

  /// The plain ink of a mark whose maker is not known.
  static LineInk plain(ColorScheme scheme) =>
      LineInk(hand: InkHand.plain, ink: InkColor.plain(scheme));

  /// [makerId]'s ink in a household of [roster], drawn for [meId]. [own]
  /// says whose change it is when that is known otherwise (a tick made on
  /// this screen before the person's id is known). A maker in [former] no
  /// longer lives there: their ink stays, faded ([InkColor.faded]).
  static LineInk of({
    required String? makerId,
    required String? meId,
    required Iterable<String> roster,
    required ThemeData theme,
    bool animate = true,
    double speed = 1,
    String? arrivalName,
    String? announcement,
    bool? own,
    Set<String> former = const {},
  }) {
    if (makerId == null) {
      return LineInk(
        hand: InkHand.plain,
        ink: InkColor.plain(theme.colorScheme),
        own: own ?? false,
        animate: animate,
        speed: speed,
      );
    }
    final ink = InkColor.of(
      makerId,
      theme.brightness,
      roster: roster,
      surface: theme.colorScheme.surface,
    );
    return LineInk(
      hand: InkHand.of(makerId),
      ink: former.contains(makerId)
          ? InkColor.faded(ink, theme.colorScheme)
          : ink,
      own: own ?? makerId == meId,
      animate: animate,
      speed: speed,
      arrivalName: arrivalName,
      announcement: announcement,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LineInk &&
      other.hand == hand &&
      other.ink == ink &&
      other.own == own &&
      other.animate == animate &&
      other.speed == speed &&
      other.arrivalName == arrivalName &&
      other.announcement == announcement;

  @override
  int get hashCode =>
      Object.hash(hand, ink, own, animate, speed, arrivalName, announcement);
}
