import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsBinding;
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../../services/scan/household_suggestion_engine.dart';
import '../../theme/spacing.dart';
import '../../utils/grocery_category_label.dart';
import '../../utils/item_glyph.dart';
import '../../utils/list_composer_parser.dart';
import '../../theme/animations.dart';
import '../app_icon.dart';
import '../item_icon.dart';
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

/// The add line's limit, per item rather than per field: a pasted list is
/// several items (`splitComposerItems`), and cutting the whole field at
/// [kMaxItemNameRunes] dropped every item past it. Text whose items all fit
/// is kept; one item is cut as [RuneLimitFormatter] cuts it; in a pasted
/// list only the line that is too long is cut.
class _AddLineRuneLimit extends TextInputFormatter {
  const _AddLineRuneLimit();

  static const _oneItem = RuneLimitFormatter(kMaxItemNameRunes);

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    if (splitComposerItems(text)
        .every((item) => item.runes.length <= kMaxItemNameRunes)) {
      return newValue;
    }
    if (!text.contains('\n')) {
      return _oneItem.formatEditUpdate(oldValue, newValue);
    }
    final cut = text
        .split('\n')
        .map((line) => line.runes.length <= kMaxItemNameRunes
            ? line
            : String.fromCharCodes(line.runes.take(kMaxItemNameRunes)))
        .join('\n');
    return TextEditingValue(
      text: cut,
      selection: TextSelection.collapsed(offset: cut.length),
    );
  }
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
    this.tapRegionGroupId,
    this.hint,
    this.pictures = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onAdd;

  /// The list draws item pictures: the "+" turns into the picture of what
  /// is being typed once it is known (plan 072).
  final bool pictures;

  /// The field's placeholder; "Add an item" when null. An empty shopping list
  /// asks "What do you need?" (D-79).
  final String? hint;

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
      // As tall with the camera as without it, so the line does not move
      // when the first launch's list (no camera) becomes the real one.
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
        child: Row(
          children: [
            SizedBox(
              width: MitlistSpacing.space11,
              height: MitlistSpacing.space11,
              child: Center(
                child: pictures
                    ? _AddLinePicture(controller: controller)
                    : AppIcon(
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
                // "Done" makes Flutter close and reopen the field's connection.
                // In a browser with the accessibility tree on, the reopened
                // one hears nothing: every item after the first was lost.
                textInputAction:
                    kIsWeb && SemanticsBinding.instance.semanticsEnabled
                        ? TextInputAction.none
                        : TextInputAction.done,
                inputFormatters: const [_AddLineRuneLimit()],
                // Return adds; the field stays focused for the next item.
                onSubmitted: (_) => onAdd(),
                onEditingComplete: () {},
                decoration: InputDecoration(
                  hintText: hint ?? l10n.composerAddItem,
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
                // suggestion's name, so it travels with the pick. Its amount
                // stays: "2 mil" and Milk is two of it.
                final typed = controller.text;
                controller.text = composerWithName(typed, suggestion.name);
                widget.onSuggestionSelected
                    ?.call(suggestion, composerQuery(typed));
                widget.onAdd();
              },
            ),
        ],
      ),
    );
  }
}

/// The add line's "+", which becomes the picture of the word being typed as
/// soon as it names a thing (plan 072): the picture arrives on the snap
/// spring, from a little smaller, in the same frame as the keystroke. Only a
/// whole item, never a guess from its kind, and only from three letters.
class _AddLinePicture extends StatefulWidget {
  const _AddLinePicture({required this.controller});

  final TextEditingController controller;

  @override
  State<_AddLinePicture> createState() => _AddLinePictureState();
}

class _AddLinePictureState extends State<_AddLinePicture>
    with SingleTickerProviderStateMixin {
  String? _emoji;
  String _name = '';
  SpringMotion? _pop;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
    _onText();
  }

  @override
  void didUpdateWidget(_AddLinePicture old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
      _onText();
    }
  }

  void _onText() {
    final text = widget.controller.text.trim();
    String? emoji;
    if (text.runes.length >= 3 && !text.contains('\n')) {
      final found = itemGlyphFor(name: text);
      if (found != null && found.match == ItemGlyphMatch.item) {
        emoji = found.glyph.emoji;
      }
    }
    if (emoji == _emoji) return;
    final arrives =
        emoji != null && mounted && MitlistAnimations.enabled(context);
    setState(() {
      _emoji = emoji;
      _name = text;
    });
    if (arrives) {
      final pop = _pop ??= SpringMotion(
        vsync: this,
        spring: MitlistSprings.snap,
        value: 1,
      );
      pop.jump(0.7);
      pop.to(1);
    } else {
      _pop?.jump(1);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    _pop?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_emoji == null) {
      return AppIcon(name: 'plus', size: 22, color: scheme.onSurfaceVariant);
    }
    final picture = ExcludeSemantics(
      child: ItemIcon(name: _name, size: 20),
    );
    final pop = _pop;
    if (pop == null) return picture;
    return AnimatedBuilder(
      animation: pop,
      builder: (context, child) => Transform.scale(
        scale: pop.value,
        child: Opacity(opacity: pop.value.clamp(0.0, 1.0), child: child),
      ),
      child: picture,
    );
  }
}
