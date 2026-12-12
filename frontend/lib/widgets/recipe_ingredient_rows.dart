import 'package:flutter/material.dart';

import '../theme/spacing.dart';
import '../utils/recipe_ingredient_sections.dart';

/// An ingredient's words with its note muted after them, as in "Onion,
/// finely chopped", starting with a capital in every language. The note is
/// never scaled or added to a list.
class RecipeIngredientLabel extends StatelessWidget {
  final String text;
  final String note;
  final TextStyle? style;

  const RecipeIngredientLabel(
    this.text, {
    super.key,
    this.note = '',
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    final base = style ?? Theme.of(context).textTheme.bodyMedium;
    final trimmed = note.trim();
    return Text.rich(
      TextSpan(
        text: displayIngredientName(text),
        children: [
          if (trimmed.isNotEmpty)
            TextSpan(
              text: ', $trimmed',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
      style: base,
    );
  }
}

/// The heading of a group of ingredients ("For the sauce"), as the recipe
/// wrote it.
class RecipeIngredientGroupHeading extends StatelessWidget {
  final String text;

  const RecipeIngredientGroupHeading(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
        top: MitlistSpacing.md,
        bottom: MitlistSpacing.xs,
      ),
      child: Semantics(
        header: true,
        child: Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleSmall,
        ),
      ),
    );
  }
}
