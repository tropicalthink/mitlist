import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../services/scan/household_suggestion_engine.dart';
import '../../theme/spacing.dart';
import '../../utils/grocery_category_label.dart';
import '../app_icon.dart';
import '../item_icon.dart';
import 'list_suggestion_line.dart';

/// Where new items are written, pinned above the list's lines: a "+" where
/// the checkbox would be and the words after it. Return adds the item and
/// keeps the keyboard up for the next.
/// "2 avocados" and "500 g flour" are read as amounts.
class ListAddLine extends StatelessWidget {
  const ListAddLine({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onAdd,
    this.onScan,
    this.tapRegionGroupId,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onAdd;

  /// Taps inside widgets of the same tap region group (the suggestions under
  /// the line) are not "outside" the field, so they keep its focus.
  final Object? tapRegionGroupId;

  /// Read a written or printed list from a photo; null hides the camera.
  final VoidCallback? onScan;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.sm),
      child: Row(
        children: [
          SizedBox(
            width: MitlistSpacing.space11,
            height: MitlistSpacing.space11,
            child: Center(
              child: AppIcon(
                name: 'plus',
                size: 22,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: TextField(
              key: const ValueKey('list-add-line'),
              controller: controller,
              focusNode: focusNode,
              groupId: tapRegionGroupId ?? EditableText,
              style: theme.textTheme.bodyLarge?.copyWith(height: 1.3),
              textCapitalization: TextCapitalization.sentences,
              // Several lines are kept, so a pasted list arrives as its
              // items; Return still adds (a text keyboard, not a multiline
              // one) and adds every line at once.
              minLines: 1,
              maxLines: 4,
              keyboardType: TextInputType.text,
              textInputAction: TextInputAction.done,
              // Return adds; the field stays focused for the next item.
              onSubmitted: (_) => onAdd(),
              onEditingComplete: () {},
              decoration: InputDecoration(
                hintText: l10n.composerAddItem,
                isCollapsed: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                contentPadding: const EdgeInsets.symmetric(
                  vertical: MitlistSpacing.sm + 2,
                ),
              ),
            ),
          ),
          if (onScan != null)
            IconButton(
              key: const ValueKey('list-add-scan'),
              icon: AppIcon(name: 'camera', color: scheme.onSurfaceVariant),
              tooltip: l10n.composerScanList,
              onPressed: onScan,
            ),
        ],
      ),
    );
  }
}

/// What matches the words being typed, as up to [maxLines] faint lines
/// right under the add line. Tapping one adds it, linked to the item it
/// names. A match already on the list says so, because tapping it brings a
/// checked-off row back (or leaves an open one alone) instead of adding.
///
/// The sources answer at different moments, so the lines can change while a
/// finger is on one. What was under the finger when it went down stays until
/// it lifts, so the tap lands on the line the person aimed at.
class ListComposerSuggestions extends StatefulWidget {
  const ListComposerSuggestions({
    super.key,
    required this.controller,
    required this.onAdd,
    this.suggestions = const [],
    this.onSuggestionSelected,
    this.maxLines = 4,
    this.pictures = false,
  });

  /// Each line shows its item's picture (shopping lists).
  final bool pictures;

  final TextEditingController controller;
  final VoidCallback onAdd;
  final List<HouseholdSuggestion> suggestions;
  final int maxLines;

  /// A suggestion was tapped; [typedQuery] is the text it replaced.
  final void Function(HouseholdSuggestion suggestion, String typedQuery)?
      onSuggestionSelected;

  @override
  State<ListComposerSuggestions> createState() =>
      _ListComposerSuggestionsState();
}

class _ListComposerSuggestionsState extends State<ListComposerSuggestions> {
  /// The lines as they were when a finger went down, kept until it lifts.
  List<HouseholdSuggestion>? _held;
  int _fingers = 0;

  List<HouseholdSuggestion> get _shown =>
      _held ?? widget.suggestions.take(widget.maxLines).toList();

  void _down(PointerDownEvent _) {
    _fingers++;
    _held ??= _shown;
  }

  void _lifted(PointerEvent _) {
    if (_fingers > 0) _fingers--;
    // The tap itself runs after this, against the lines already built.
    if (_fingers == 0 && _held != null && mounted) {
      setState(() => _held = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    if (shown.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final controller = widget.controller;
    return Listener(
      onPointerDown: _down,
      onPointerUp: _lifted,
      onPointerCancel: _lifted,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final suggestion in shown)
            ListSuggestionLine(
              key: ValueKey(
                  'suggestion-${suggestion.canonicalItemId ?? suggestion.name}'),
              name: suggestion.name,
              picture: widget.pictures
                  ? ItemIcon(
                      canonicalItemId: suggestion.canonicalItemId,
                      name: suggestion.name,
                      category: suggestion.category,
                    )
                  : null,
              icon: !suggestion.isOnList
                  ? 'plus'
                  : suggestion.onListChecked
                      ? 'removeDoneOutline'
                      : 'check',
              detail: suggestion.isOnList
                  ? (suggestion.onListChecked
                      ? l10n.composerSuggestionCheckedOff
                      : l10n.composerSuggestionOnList)
                  // With a picture the picture says what kind of thing it is;
                  // without one, its aisle in the reader's words (the
                  // catalog's codes are English).
                  : widget.pictures
                      ? null
                      : groceryCategoryLabel(l10n, suggestion.category),
              onTap: () {
                // What was typed ("nutella") is gone once the field takes the
                // suggestion's name, so it travels with the pick.
                final typed = controller.text;
                controller.text = suggestion.name;
                widget.onSuggestionSelected?.call(suggestion, typed);
                widget.onAdd();
              },
            ),
        ],
      ),
    );
  }
}
