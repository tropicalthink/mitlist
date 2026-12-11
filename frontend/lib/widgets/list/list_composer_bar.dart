import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../../services/scan/household_suggestion_engine.dart';
import '../../theme/spacing.dart';
import '../../utils/grocery_category_label.dart';
import '../app_icon.dart';
import 'list_suggestion_line.dart';

/// The longest item name the server takes, counted in runes.
const int kMaxItemNameRunes = 200;

/// The longest list name the server takes, counted in runes.
const int kMaxListNameRunes = 100;

/// Stops a field at [maxRunes] runes, the way the server counts a name.
/// `maxLength` counts letters as drawn, so a name with accents written as
/// two code points, or with emoji, passed it and was refused.
class RuneLimitFormatter extends TextInputFormatter {
  const RuneLimitFormatter(this.maxRunes);

  final int maxRunes;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    final over = text.runes.length - maxRunes;
    if (over <= 0) return newValue;
    // An input method still composing a word is cut once it commits it.
    if (newValue.composing.isValid && !newValue.composing.isCollapsed) {
      return newValue;
    }
    // What does not fit comes off the end of what this edit wrote (typed,
    // pasted, or the word an input method composed), never off the end of
    // the name: typing into a full name changes nothing.
    final (start, end) = _written(oldValue, newValue);
    final written = text.substring(start, end).runes.toList();
    if (written.length < over) {
      // Over the limit before this edit too: keep the start.
      final cut = String.fromCharCodes(text.runes.take(maxRunes));
      return TextEditingValue(
        text: cut,
        selection: TextSelection.collapsed(
          offset: newValue.selection.extentOffset.clamp(0, cut.length),
        ),
      );
    }
    final cutFrom = start +
        String.fromCharCodes(written.take(written.length - over)).length;
    final result = text.replaceRange(cutFrom, end, '');
    final offset = newValue.selection.extentOffset;
    return TextEditingValue(
      text: result,
      selection: TextSelection.collapsed(
        offset: (offset <= cutFrom
                ? offset
                : offset >= end
                    ? offset - (end - cutFrom)
                    : cutFrom)
            .clamp(0, result.length),
      ),
    );
  }

  /// Where in [newValue] the text this edit wrote is: what differs from
  /// [oldValue], and the word an input method was composing there.
  static (int, int) _written(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final before = oldValue.text;
    final after = newValue.text;
    final shorter = before.length < after.length ? before.length : after.length;
    var prefix = 0;
    while (prefix < shorter &&
        before.codeUnitAt(prefix) == after.codeUnitAt(prefix)) {
      prefix++;
    }
    var suffix = 0;
    while (suffix < shorter - prefix &&
        before.codeUnitAt(before.length - 1 - suffix) ==
            after.codeUnitAt(after.length - 1 - suffix)) {
      suffix++;
    }
    var start = prefix;
    var end = after.length - suffix;
    final composing = oldValue.composing;
    if (composing.isValid && !composing.isCollapsed) {
      final composedEnd = composing.end + after.length - before.length;
      if (start >= end) {
        start = composing.start;
        end = composedEnd;
      } else {
        start = start < composing.start ? start : composing.start;
        end = end > composedEnd ? end : composedEnd;
      }
    }
    start = start.clamp(0, after.length);
    end = end.clamp(start, after.length);
    // Never split a character written as two code units.
    bool splits(int i) =>
        i > 0 &&
        i < after.length &&
        _isLead(after.codeUnitAt(i - 1)) &&
        _isTrail(after.codeUnitAt(i));
    if (splits(start)) start--;
    if (splits(end)) end++;
    return (start, end);
  }

  static bool _isLead(int unit) => unit >= 0xD800 && unit <= 0xDBFF;
  static bool _isTrail(int unit) => unit >= 0xDC00 && unit <= 0xDFFF;
}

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
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onAdd;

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
              style: theme.textTheme.bodyLarge?.copyWith(height: 1.3),
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              inputFormatters: const [RuneLimitFormatter(kMaxItemNameRunes)],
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
class ListComposerSuggestions extends StatelessWidget {
  const ListComposerSuggestions({
    super.key,
    required this.controller,
    required this.onAdd,
    this.suggestions = const [],
    this.onSuggestionSelected,
    this.maxLines = 4,
  });

  final TextEditingController controller;
  final VoidCallback onAdd;
  final List<HouseholdSuggestion> suggestions;
  final int maxLines;

  /// A suggestion was tapped; [typedQuery] is the text it replaced.
  final void Function(HouseholdSuggestion suggestion, String typedQuery)?
      onSuggestionSelected;

  @override
  Widget build(BuildContext context) {
    if (suggestions.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final suggestion in suggestions.take(maxLines))
          ListSuggestionLine(
            key: ValueKey(
                'suggestion-${suggestion.canonicalItemId ?? suggestion.name}'),
            name: suggestion.name,
            icon: !suggestion.isOnList
                ? 'plus'
                : suggestion.onListChecked
                    ? 'removeDoneOutline'
                    : 'check',
            detail: suggestion.isOnList
                ? (suggestion.onListChecked
                    ? l10n.composerSuggestionCheckedOff
                    : l10n.composerSuggestionOnList)
                : groceryCategoryLabel(l10n, suggestion.category),
            onTap: () {
              // What was typed ("nutella") is gone once the field takes the
              // suggestion's name, so it travels with the pick.
              final typed = controller.text;
              controller.text = suggestion.name;
              onSuggestionSelected?.call(suggestion, typed);
              onAdd();
            },
          ),
      ],
    );
  }
}
