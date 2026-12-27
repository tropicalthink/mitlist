import 'package:flutter/material.dart';

import '../../l10n/first_words.dart';
import '../../models/list_models.dart';
import '../../moments/line_ink.dart';
import '../../moments/pieces/ink_check.dart';
import '../../moments/pieces/ink_strike_text.dart';
import '../../moments/pieces/ink_stroke.dart';
import '../../theme/spacing.dart';
import '../../utils/list_item_edit.dart';
import '../app_tap.dart';
import '../item_icon.dart';
import '../whole_words.dart';

/// How a line of a list looks: the checkbox, the picture, the words with
/// their amount and what stands under them. The first list of a first visit
/// is made of these; [ListItemLine] is one with all a real list adds to it.
class ListLine extends StatelessWidget {
  const ListLine({
    super.key,
    required this.item,
    required this.onToggle,
    this.onEdit,
    this.onEditAt,
    this.onRemove,
    this.focusNode,
    this.checked,
    this.showPicture = false,
    this.category = '',
    this.currency = 'USD',
    this.ink,
    this.details,
    this.failed = false,
    this.fields,
    this.around,
    this.under,
    this.end = const [],
    this.tapRegionGroupId = EditableText,
  });

  final ListItem item;
  final ValueChanged<bool> onToggle;

  /// Tap on the words.
  final VoidCallback? onEdit;

  /// Tap on the name itself, with the character that was tapped.
  final ValueChanged<int>? onEditAt;

  /// The Delete key on the line.
  final VoidCallback? onRemove;
  final FocusNode? focusNode;

  /// Shown ticked state when it runs ahead of [item].
  final bool? checked;

  /// The item's picture after the checkbox (shopping lines).
  final bool showPicture;

  /// The catalog category of the item's linked canonical, when known.
  final String category;

  /// The price's currency code.
  final String currency;

  /// Whose hand and ink the tick and strike are drawn in (plan 072); null
  /// draws them in the plain ink.
  final LineInk? ink;

  /// The words under the name.
  final String? details;

  /// [details] say what went wrong with the line.
  final bool failed;

  /// The fields it is edited in, in place of its words.
  final Widget? fields;

  /// What a screen reader is told about the words, put around them.
  final Widget Function(Widget words)? around;

  /// Another row under the words, with its own room below it.
  final Widget? under;

  /// What stands after the amount.
  final List<Widget> end;

  final Object tapRegionGroupId;

  static TextStyle? nameStyle(BuildContext context) =>
      Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.3);

  static TextStyle? detailStyle(BuildContext context, {bool failed = false}) {
    final theme = Theme.of(context);
    return theme.textTheme.bodySmall?.copyWith(
      color:
          failed ? theme.colorScheme.error : theme.colorScheme.onSurfaceVariant,
      height: 1.3,
    );
  }

  /// "2 l · 3,00 €" in German: the amount and price, at the end of the
  /// name's row.
  static String? facts(ListItem item, String currency, {String? locale}) {
    final quantity = formatItemAmount(item.quantity, locale: locale);
    final amount = item.quantity > 1 || item.unit.isNotEmpty
        ? (item.unit.isNotEmpty ? '$quantity ${item.unit}' : '$quantity×')
        : null;
    final price = item.priceCents != null && item.priceCents! > 0
        ? formatItemPrice(item.priceCents!, currency, locale: locale)
        : null;
    final parts = [amount, price].whereType<String>().toList();
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// The character of [text] under [position] when laid out like the
  /// line's name in [maxWidth].
  static int _caretOffsetAt(
    BuildContext context,
    String text,
    TextStyle? style,
    Offset position,
    double maxWidth,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: InkStrikeText.linesFor(context),
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
    final offset = painter.getPositionForOffset(position).offset;
    painter.dispose();
    return offset.clamp(0, text.length);
  }

  Widget _name(BuildContext context, LineInk lineInk) {
    final scheme = Theme.of(context).colorScheme;
    final nameStyle = ListLine.nameStyle(context);
    Widget name(TextStyle? style) => InkStrikeText(
          text: item.name,
          maxLines: InkStrikeText.linesFor(context),
          struck: checked ?? item.checked,
          style: style ?? const TextStyle(),
          color: scheme.onSurface,
          struckColor: scheme.onSurfaceVariant,
          hand: lineInk.hand,
          ink: lineInk.ink,
          animate: lineInk.animate,
          speed: lineInk.speed,
          // The strike follows the tick, as the pen leaves the box.
          delay: InkStroke.strokeTime(lineInk.speed) * 0.55,
        );
    TextStyle? fitting(double room) =>
        WholeWords.styleFor(context, item.name, nameStyle, maxWidth: room);
    final words = WholeWords.mayShrink(context, item.name)
        ? LayoutBuilder(
            builder: (context, constraints) =>
                name(fitting(constraints.maxWidth)))
        : name(nameStyle);
    final onEditAt = this.onEditAt;
    if (onEditAt == null) return words;
    return LayoutBuilder(
      builder: (context, constraints) => GestureDetector(
        key: ValueKey('item-line-name-${item.id}'),
        behavior: HitTestBehavior.opaque,
        // Only a finger needs the caret where it tapped. A screen reader
        // edits through the whole line's tap, a target of full height,
        // instead of a second one as tall as the words.
        excludeFromSemantics: true,
        onTapUp: (details) => onEditAt(
          _caretOffsetAt(
            context,
            item.name,
            fitting(constraints.maxWidth),
            details.localPosition,
            constraints.maxWidth,
          ),
        ),
        child: words,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = firstWordsOf(context);
    final scheme = Theme.of(context).colorScheme;
    final lineInk = ink ?? LineInk.plain(scheme);
    final detailStyle = ListLine.detailStyle(context, failed: failed);
    final editing = fields != null;
    final facts = editing
        ? null
        : ListLine.facts(item, currency,
            locale: Localizations.maybeLocaleOf(context)?.toString());
    final words = fields ?? _name(context, lineInk);
    final said = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (facts == null)
          words
        else
          Row(
            children: [
              Expanded(child: words),
              const SizedBox(width: MitlistSpacing.sm),
              // A long amount gives way before the name does.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.4,
                ),
                child: Text(
                  facts,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: detailStyle,
                ),
              ),
            ],
          ),
        if (details case final details?)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              details,
              maxLines: InkStrikeText.linesFor(context),
              overflow: TextOverflow.ellipsis,
              style: detailStyle,
            ),
          ),
      ],
    );

    final line = Padding(
      // The check brings its own room on the left; amounts end on the page
      // margin.
      padding: const EdgeInsets.only(
          left: MitlistSpacing.sm, right: MitlistSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          InkCheck(
            value: checked ?? item.checked,
            onChanged: onToggle,
            size: 22,
            hand: lineInk.hand,
            ink: lineInk.ink,
            own: lineInk.own,
            animate: lineInk.animate,
            speed: lineInk.speed,
            semanticLabelOn: l10n.listItemMarkUnchecked(item.name),
            semanticLabelOff: l10n.listItemMarkChecked(item.name),
          ),
          if (showPicture)
            ItemIcon(
              canonicalItemId: item.canonicalItemId,
              name: item.name,
              category: category,
              dimmed: checked ?? item.checked,
            ),
          Expanded(
            child: Padding(
              // A row under the words takes the bottom padding into its tap.
              padding: under == null
                  ? const EdgeInsets.symmetric(vertical: MitlistSpacing.sm)
                  : const EdgeInsets.only(top: MitlistSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // While edited the words are fields with names of their own.
                  if (editing)
                    said
                  else
                    around?.call(said) ?? TapWords(child: said),
                  if (under case final under?) under,
                ],
              ),
            ),
          ),
          ...end,
        ],
      ),
    );

    // Taps anywhere on the line (and on the edit controls sharing its
    // group) count as inside the field, so reaching for them does not end
    // the edit first.
    return TapRegion(
      groupId: tapRegionGroupId,
      child: Material(
        color: editing ? scheme.surfaceContainerLow : Colors.transparent,
        child: AppTapAround(
          ink: true,
          onTap: editing ? null : onEdit,
          onRemove: editing ? null : onRemove,
          focusNode: focusNode,
          child: line,
        ),
      ),
    );
  }
}
