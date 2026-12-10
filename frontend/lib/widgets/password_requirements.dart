import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/animations.dart';
import '../theme/colors.dart';
import '../theme/spacing.dart';
import '../theme/typography.dart';
import '../utils/password_policy.dart';

/// The password rule under the password field, ticked once [password]
/// meets it.
class PasswordRequirements extends StatelessWidget {
  final String password;

  const PasswordRequirements({super.key, required this.password});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    final met = PasswordPolicy.isSatisfied(password);
    final color =
        met ? MitlistColors.success500 : theme.colorScheme.onSurfaceVariant;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnimatedSwitcher(
          duration:
              disableAnimations ? Duration.zero : MitlistAnimations.medium,
          child: Icon(
            met ? Icons.check_circle_rounded : Icons.circle_outlined,
            key: ValueKey(met),
            size: 14,
            color: color,
            // The icon duplicates the colour cue for anyone who cannot
            // distinguish the two states by colour alone.
            semanticLabel: met ? l10n.commonDone : null,
          ),
        ),
        const SizedBox(width: MitlistSpacing.xs),
        Expanded(
          child: Text(
            l10n.passwordRequirementLength,
            style: MitlistTypography.labelXSmall(color: color),
          ),
        ),
      ],
    );
  }
}
