import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/spacing.dart';
import 'app_icon.dart';
import 'app_tap.dart';
import 'attachment_image.dart';
import 'plain_row.dart';
import 'whole_words.dart';
import '../moments/pieces/ink_strike_text.dart';

/// A recipe wherever recipes are listed (Kitchen, a cookbook): its picture,
/// its name over two lines, one line about it.
class RecipeRow extends StatelessWidget {
  const RecipeRow({
    super.key,
    required this.title,
    this.titleStyled,
    this.imageUrl,
    required this.showsPicture,
    this.about = '',
    this.leading,
    this.trailing,
    this.checked,
    required this.onTap,
  });

  final String title;

  /// [title] drawn in a way of its own, as the Kitchen marks what is often
  /// cooked.
  final Widget? titleStyled;
  final String? imageUrl;

  /// Whether pictures have a place in this list: as soon as one recipe on it
  /// has a photo, so that every name starts at the same edge.
  final bool showsPicture;
  final String about;
  final Widget? leading;
  final Widget? trailing;

  /// For a list to pick from: whether this one is picked.
  final bool? checked;
  final VoidCallback? onTap;

  static TextStyle? titleStyle(BuildContext context) => Theme.of(context)
      .textTheme
      .bodyLarge
      ?.copyWith(fontWeight: FontWeight.w500);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PlainRow(
      onTap: onTap,
      child: Row(
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: MitlistSpacing.space3),
          ],
          if (showsPicture) ...[
            // The title beside it says whose picture it is.
            ExcludeSemantics(
              child: RecipeThumbnail(imageUrl: imageUrl, title: title),
            ),
            const SizedBox(width: MitlistSpacing.space3),
          ],
          Expanded(
            child: TapWords(
              checked: checked,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  titleStyled ??
                      WholeWords(
                        title,
                        style: titleStyle(context),
                        maxLines: InkStrikeText.linesFor(context),
                      ),
                  if (about.isNotEmpty)
                    Text(
                      about,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// A recipe's photo, small and square; without one (or while it cannot be
/// read) a quiet tile with the kitchen's knife and fork.
class RecipeThumbnail extends StatelessWidget {
  const RecipeThumbnail({
    super.key,
    required this.imageUrl,
    required this.title,
    this.size = MitlistSpacing.space14,
  });

  final String? imageUrl;
  final String title;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final url = imageUrl;
    final none = Container(
      width: size,
      height: size,
      color: colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: AppIcon(
        name: 'restaurant',
        size: MitlistSpacing.space5,
        color: colorScheme.onSurfaceVariant,
      ),
    );
    if (url == null || url.isEmpty) return none;
    return Semantics(
      label: AppLocalizations.of(context)!.recipeImageSemantics(title),
      child: AttachmentImage(
        cacheKey: url,
        url: url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth:
            (size * MediaQuery.devicePixelRatioOf(context) * 1.5).round(),
        placeholder: Container(
          width: size,
          height: size,
          color: colorScheme.surfaceContainerHighest,
        ),
        errorBuilder: (_, __, ___) => none,
      ),
    );
  }
}
