import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/spacing.dart';
import 'animated_check_toggle.dart';
import 'app_tap.dart';

/// "Remember me": the whole row is the checkbox.
class RememberMeRow extends StatelessWidget {
  const RememberMeRow({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    return AppTap(
      button: false,
      ink: true,
      checked: value,
      onTap: onChanged == null ? null : () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
        child: Row(
          children: [
            ExcludeFocus(
              child: ExcludeSemantics(
                child: AnimatedCheckToggle(value: value, onChanged: onChanged),
              ),
            ),
            const SizedBox(width: MitlistSpacing.sm),
            Flexible(
              child: Text(AppLocalizations.of(context)!.authLoginRememberMe),
            ),
          ],
        ),
      ),
    );
  }
}
