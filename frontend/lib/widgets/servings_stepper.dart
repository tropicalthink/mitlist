import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/spacing.dart';
import '../theme/typography.dart';
import 'app_icon.dart';

/// "Servings  [-] 6 [+]": the count a recipe's amounts are shown for. Never
/// under one; read out as "Serves 6".
class ServingsStepper extends StatelessWidget {
  const ServingsStepper({
    super.key,
    required this.servings,
    required this.onChanged,
  });

  final int servings;
  final ValueChanged<int> onChanged;

  static const _max = 99;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = IconButton.styleFrom(
      shape: const RoundedRectangleBorder(),
      side: BorderSide(color: scheme.outline),
      minimumSize: const Size.square(MitlistSpacing.space11),
    );
    return Row(
      children: [
        Expanded(
          child: Text(
            l10n.recipeDetailServings,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium,
          ),
        ),
        IconButton(
          tooltip: l10n.mealPlanFewerServings,
          style: style,
          icon: const AppIcon(name: 'minus'),
          onPressed: servings > 1 ? () => onChanged(servings - 1) : null,
        ),
        Semantics(
          label: l10n.recipeServesLabel(servings),
          liveRegion: true,
          excludeSemantics: true,
          child: SizedBox(
            width: MitlistSpacing.space12,
            child: Text(
              '$servings',
              textAlign: TextAlign.center,
              style: MitlistTypography.figure(color: scheme.onSurface),
            ),
          ),
        ),
        IconButton(
          tooltip: l10n.mealPlanMoreServings,
          style: style,
          icon: const AppIcon(name: 'plus'),
          onPressed: servings < _max ? () => onChanged(servings + 1) : null,
        ),
      ],
    );
  }
}
