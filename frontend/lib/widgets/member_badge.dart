import 'package:flutter/material.dart';

import '../moments/ink.dart';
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
  });

  final String userId;
  final String initials;
  final Iterable<String> roster;
  final double size;

  /// Ring the badge in the person's ink (plan 072, law 1) instead of the
  /// controls' outline: where the badge stands for the person's own marks.
  final bool inked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = MemberColors.of(userId, theme.brightness, roster);
    final large = size >= MitlistSpacing.space8;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.background,
            shape: BoxShape.circle,
            border: inked
                ? Border.all(
                    color: InkColor.of(
                      userId,
                      theme.brightness,
                      roster: roster,
                      surface: theme.colorScheme.surface,
                    ),
                    width: 1.5,
                  )
                : Border.all(color: theme.colorScheme.outline, width: 1),
          ),
          child: Center(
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
          ),
        ),
      ),
    );
  }
}
