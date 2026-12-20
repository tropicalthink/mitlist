import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../moments/ink.dart';
import '../moments/pieces/re_ink.dart';
import '../theme/member_colors.dart';
import '../theme/spacing.dart';
import '../theme/typography.dart';

/// A household member's initials in their own colour (distinct within the
/// household, see [MemberColors]). Decorative: the row it sits in names the
/// person.
class MemberBadge extends StatelessWidget {
  const MemberBadge({
    super.key,
    required this.userId,
    required this.initials,
    this.roster = const [],
    this.size = MitlistSpacing.space6,
    this.inked = false,
    this.faded = false,
  });

  final String userId;
  final String initials;
  final Iterable<String> roster;
  final double size;

  /// Ring the badge in the person's ink (plan 072, law 1) instead of the
  /// controls' outline: where the badge stands for the person's own marks.
  final bool inked;

  /// Someone who no longer lives there: their colour stays on what they
  /// did, faded, never removed (plan 072, thread 8).
  final bool faded;

  /// How strong a former member's badge stays.
  static const double fadedOpacity = 0.55;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reInk = ReInk.of(context);
    Widget badge;
    if (reInk != null && reInk.coversUser(userId)) {
      // A merge playing: the badge clouds from the guest's colour into the
      // person's, repainting only itself (the letters' colour is the same
      // for every member).
      final (from, to) = reInk.badges(theme.brightness);
      final (inkFrom, inkTo) = reInk.inks(theme);
      badge = SizedBox.square(
        dimension: size,
        child: CustomPaint(
          key: const ValueKey('member-badge-reink'),
          painter: _ReInkBadgePainter(
            progress: reInk.progress,
            from: from.background,
            to: to.background,
            border: inked
                ? (inkFrom, inkTo)
                : (theme.colorScheme.outline, theme.colorScheme.outline),
            width: inked ? 1.5 : 1,
          ),
          child: _letters(theme, to),
        ),
      );
    } else {
      final colors = MemberColors.of(userId, theme.brightness, roster);
      badge = _paint(
        theme,
        colors,
        inked
            ? InkColor.of(
                userId,
                theme.brightness,
                roster: roster,
                surface: theme.colorScheme.surface,
              )
            : null,
      );
    }
    if (faded) badge = Opacity(opacity: fadedOpacity, child: badge);
    return ExcludeSemantics(child: badge);
  }

  Widget _letters(ThemeData theme, MemberColors colors) {
    final large = size >= MitlistSpacing.space8;
    return Center(
      child: MediaQuery.withNoTextScaling(
        child: Text(
          initials.isEmpty ? '?' : initials,
          maxLines: 1,
          style: (large
                  ? theme.textTheme.labelMedium?.copyWith(
                      color: colors.foreground,
                    )
                  : MitlistTypography.labelXSmall(
                      color: colors.foreground,
                    ))
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }

  Widget _paint(ThemeData theme, MemberColors colors, Color? ink) {
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.background,
          shape: BoxShape.circle,
          border: inked && ink != null
              ? Border.all(color: ink, width: 1.5)
              : Border.all(color: theme.colorScheme.outline, width: 1),
        ),
        child: _letters(theme, colors),
      ),
    );
  }
}

/// A badge's circle and ring while a merge re-inks it: read from [progress]
/// at paint time, so only the badge repaints.
class _ReInkBadgePainter extends CustomPainter {
  _ReInkBadgePainter({
    required this.progress,
    required this.from,
    required this.to,
    required this.border,
    required this.width,
  }) : super(repaint: progress);

  final ValueListenable<double> progress;
  final Color from;
  final Color to;
  final (Color, Color) border;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value.clamp(0.0, 1.0);
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    canvas.drawCircle(
        centre, radius, Paint()..color = Color.lerp(from, to, t)!);
    canvas.drawCircle(
      centre,
      radius - width / 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = Color.lerp(border.$1, border.$2, t)!,
    );
  }

  @override
  bool shouldRepaint(_ReInkBadgePainter old) =>
      old.from != from ||
      old.to != to ||
      old.border != border ||
      old.width != width ||
      old.progress != progress;
}
