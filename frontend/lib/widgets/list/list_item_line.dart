import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/app_localizations.dart';
import '../../models/list_item_photo_models.dart';
import '../../models/list_models.dart';
import '../../providers/outbox_provider.dart';
import '../../providers/thread_meals_provider.dart';
import '../../moments/line_ink.dart';
import '../../moments/pieces/ink_arrival.dart';
import '../../moments/pieces/ink_check.dart';
import '../../moments/pieces/ink_stroke.dart';
import '../../moments/pieces/ink_strike_text.dart';
import '../../theme/spacing.dart';
import '../../utils/list_item_edit.dart';
import '../app_icon.dart';
import '../app_tap.dart';
import '../attachment_image.dart';
import '../item_icon.dart';
import '../spinner.dart';
import 'list_composer_bar.dart' show RuneLimitFormatter, kMaxItemNameRunes;
import '../app_input.dart';
import '../whole_words.dart';

/// One line of a list, written like a note's checklist (Apple Notes, Google
/// Keep): a checkbox and the words, nothing boxed around them.
///
/// - The checkbox ticks the item off; nothing else on the line does.
/// - Tapping the words edits them in place, with the caret where the tap
///   landed. While a line is edited its note can open as a second field
///   under the name; the screen pins the other details (amount, unit,
///   price, photo, delete) in a row above the keyboard.
/// - Long-pressing picks the line up to move it, when the list allows it.
///
/// A line is one row: the amount and price sit quietly at its end, and only
/// a note (or "claimed") adds a second line. Who added an item shows in the
/// edit controls, not on every line.
class ListItemLine extends ConsumerWidget {
  const ListItemLine({
    super.key,
    required this.item,
    required this.onToggle,
    required this.onEdit,
    this.editing = false,
    this.fieldKey,
    this.editController,
    this.editFocusNode,
    this.onSubmitEdit,
    this.onEditAt,
    this.noteController,
    this.noteFocusNode,
    this.showNoteField = false,
    this.onSubmitNote,
    this.editTapRegionGroupId,
    this.photo,
    this.photoBytes,
    this.photoSending = false,
    this.photoFailed = false,
    this.onPhotoTap,
    this.currency = 'USD',
    this.claimed = false,
    this.onMove,
    this.onDelete,
    this.focusNode,
    this.checked,
    this.showPicture = false,
    this.category = '',
    this.ink,
    this.onOpenReceipt,
  });

  /// Whose hand and ink the line's tick and strike are drawn in (plan 072);
  /// null draws them in the plain ink.
  final LineInk? ink;

  /// Opens the expense whose receipt ticked the line; default: Money's
  /// timeline with that expense open.
  final ValueChanged<String>? onOpenReceipt;

  /// The item's picture after the checkbox (shopping lines).
  final bool showPicture;

  /// The catalog category of the item's linked canonical, when known.
  final String category;

  final ListItem item;
  final ValueChanged<bool> onToggle;

  /// Tap on the words: start editing this line.
  final VoidCallback onEdit;

  final bool editing;

  /// Names the fields of the edit; default: the item's id. Kept the same
  /// while that id changes, so they stay the fields being typed in.
  final String? fieldKey;
  final TextEditingController? editController;
  final FocusNode? editFocusNode;
  final VoidCallback? onSubmitEdit;

  /// Tap on the name itself: start editing with the caret at that character
  /// offset. Without it a tap anywhere on the line calls [onEdit].
  final ValueChanged<int>? onEditAt;

  /// The note's own field, shown under the name while editing when
  /// [showNoteField] is set.
  final TextEditingController? noteController;
  final FocusNode? noteFocusNode;
  final bool showNoteField;

  /// Return in the note field.
  final VoidCallback? onSubmitNote;

  /// Shared with the edit controls outside the line, so a tap there counts
  /// as inside this line's fields.
  final Object? editTapRegionGroupId;

  /// The item's photo on the server, painted from this device once it has
  /// been seen, whatever URL the server signed this time.
  final ListItemPhoto? photo;

  /// The photo's bytes on this device (one just picked, or just sent),
  /// painted instead of [photo].
  final Uint8List? photoBytes;

  /// [photoBytes] are still on their way to the server: a ring over them.
  final bool photoSending;

  /// [photoBytes] could not be sent: a warning over them, and [onPhotoTap]
  /// retries.
  final bool photoFailed;
  final VoidCallback? onPhotoTap;

  /// The household's currency code: the price's symbol and decimals.
  final String currency;
  final bool claimed;

  /// The line moves among the open lines: long-press drags it to the
  /// [LinePlace] above it, and a screen reader moves it a place up (-1) or
  /// down (1) through this. Null where lines don't move.
  final ValueChanged<int>? onMove;

  /// The keyboard's focus on the line, for the list to put it back there.
  final FocusNode? focusNode;

  /// Deletes the line, for whoever cannot swipe it away: a screen reader's
  /// action and the Delete key.
  final VoidCallback? onDelete;

  /// Shown ticked state when it runs ahead of [item] (the shopping trip
  /// ticks a line before the cache row it was read from catches up).
  final bool? checked;

  static String formatQuantity(double value, {String? locale}) =>
      formatItemAmount(value, locale: locale);

  Widget _thumbnail(BuildContext context) {
    final cacheWidth =
        (32 * MediaQuery.devicePixelRatioOf(context) * 1.5).round();
    Widget broken(BuildContext _, Object __, StackTrace? ___) =>
        const AppIcon(name: 'imageNotSupportedOutline', size: 16);
    final bytes = photoBytes;
    if (bytes != null) {
      return Image.memory(bytes,
          fit: BoxFit.cover, cacheWidth: cacheWidth, errorBuilder: broken);
    }
    final shown = photo!;
    return AttachmentImage(
        cacheKey: shown.attachmentId,
        url: shown.url,
        fit: BoxFit.cover,
        cacheWidth: cacheWidth,
        errorBuilder: broken);
  }

  /// The character of [text] under [position] when laid out like the
  /// line's name in [maxWidth].
  static int caretOffsetAt(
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

  /// "2 l · 3,00 €" in German: the amount and price, at the end of the
  /// name's row.
  String? facts({String? locale}) {
    final quantity = formatQuantity(item.quantity, locale: locale);
    final amount = item.quantity > 1 || item.unit.isNotEmpty
        ? (item.unit.isNotEmpty ? '$quantity ${item.unit}' : '$quantity×')
        : null;
    final price = item.priceCents != null && item.priceCents! > 0
        ? formatItemPrice(item.priceCents!, currency, locale: locale)
        : null;
    final parts = [amount, price].whereType<String>().toList();
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// "ripe ones · claimed": the line under the name, when there is one.
  /// [forMeal] is the meal the line was bought for ("for Thursday's
  /// curry", plan 072 threads), last and quietest.
  String? details(AppLocalizations l10n, {String? forMeal}) {
    final parts = [
      if (item.note.isNotEmpty) item.note,
      if (claimed) l10n.listItemClaimed,
      if (forMeal != null) forMeal,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // Selects this row's flag: every outbox write re-emits the set, and only
    // the row whose flag flipped should redraw.
    final failedToSync = ref
        .watch(failedEntityIdsProvider.select((ids) => ids.contains(item.id)));
    // The meal an open line was bought for (plan 072, thread 1). Only a
    // line with a stored link watches it.
    final mealId = item.forMealPlanId;
    final meal = mealId == null || (checked ?? item.checked)
        ? null
        : ref.watch(lineMealProvider(mealId));
    final forMeal = meal == null
        ? null
        : mealLineMark(meal, l10n,
            locale: Localizations.localeOf(context).toLanguageTag(),
            now: DateTime.now());
    final nameStyle = theme.textTheme.bodyLarge?.copyWith(height: 1.3);
    final lineInk = ink ?? LineInk.plain(scheme);
    final detailStyle = theme.textTheme.bodySmall?.copyWith(
      color: failedToSync ? scheme.error : scheme.onSurfaceVariant,
      height: 1.3,
    );
    // While editing, the details sit in the controls above the keyboard.
    final detailText = failedToSync
        ? l10n.listItemFailedSave
        : editing
            ? null
            : details(l10n, forMeal: forMeal);
    final factsText = editing
        ? null
        : facts(locale: Localizations.maybeLocaleOf(context)?.toString());
    // The receipt that ticked it (plan 072, thread 3): faint, under the
    // name, and it opens the expense.
    final receipt = editing || failedToSync || !(checked ?? item.checked)
        ? null
        : item.tickedByExpenseId;
    void openReceipt() {
      final id = receipt;
      if (id == null) return;
      (onOpenReceipt ?? (id) => openReceiptExpense(context, id))(id);
    }

    final tapGroup = editTapRegionGroupId ?? EditableText;
    const bareField = InputDecoration(
      isCollapsed: true,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      filled: false,
      counterText: '',
      contentPadding: EdgeInsets.zero,
    );

    Widget words;
    if (editing && editController != null) {
      words = FieldName(
          name: l10n.commonName,
          controller: editController!,
          child: TextField(
            key: ValueKey('item-line-edit-${fieldKey ?? item.id}'),
            controller: editController,
            focusNode: editFocusNode,
            groupId: tapGroup,
            style: nameStyle,
            minLines: 1,
            maxLines: 4,
            inputFormatters: const [RuneLimitFormatter(kMaxItemNameRunes)],
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            decoration: bareField,
            onSubmitted: (_) => onSubmitEdit?.call(),
          ));
      if (showNoteField && noteController != null) {
        words = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            words,
            Padding(
              padding: const EdgeInsets.only(top: MitlistSpacing.xs),
              child: FieldName(
                  hint: l10n.listItemNoteLabel,
                  controller: noteController!,
                  child: TextField(
                    key: ValueKey('item-line-note-${fieldKey ?? item.id}'),
                    controller: noteController,
                    focusNode: noteFocusNode,
                    groupId: tapGroup,
                    style: detailStyle,
                    minLines: 1,
                    maxLines: 3,
                    maxLength: 500,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.done,
                    decoration: bareField.copyWith(
                      hintText: l10n.listItemNoteLabel,
                      hintStyle: detailStyle,
                    ),
                    onSubmitted: (_) => onSubmitNote?.call(),
                  )),
            ),
          ],
        );
      }
    } else {
      final struck = checked ?? item.checked;
      Widget name(TextStyle? style) => InkStrikeText(
            text: item.name,
            maxLines: InkStrikeText.linesFor(context),
            struck: struck,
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
      words = WholeWords.mayShrink(context, item.name)
          ? LayoutBuilder(
              builder: (context, constraints) =>
                  name(fitting(constraints.maxWidth)))
          : name(nameStyle);
      if (onEditAt != null) {
        final shown = words;
        words = LayoutBuilder(
          builder: (context, constraints) => GestureDetector(
            key: ValueKey('item-line-name-${item.id}'),
            behavior: HitTestBehavior.opaque,
            // Only a finger needs the caret where it tapped. A screen reader
            // edits through the whole line's tap, a target of full height,
            // instead of a second one as tall as the words.
            excludeFromSemantics: true,
            onTapUp: (details) => onEditAt!(
              caretOffsetAt(
                context,
                item.name,
                fitting(constraints.maxWidth),
                details.localPosition,
                constraints.maxWidth,
              ),
            ),
            child: shown,
          ),
        );
      }
    }

    // While edited the words are fields with names of their own.
    Widget said(Widget child) => editing
        ? child
        : _LineWords(
            onMove: onMove,
            onOpenReceipt: receipt == null ? null : openReceipt,
            child: child,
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
              // The receipt line takes the bottom padding into its tap.
              padding: receipt == null
                  ? const EdgeInsets.symmetric(vertical: MitlistSpacing.sm)
                  : const EdgeInsets.only(top: MitlistSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  said(Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (factsText == null)
                        words
                      else
                        Row(
                          children: [
                            Expanded(child: words),
                            const SizedBox(width: MitlistSpacing.sm),
                            // A long amount gives way before the name does.
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth:
                                    MediaQuery.sizeOf(context).width * 0.4,
                              ),
                              child: Text(
                                factsText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: detailStyle,
                              ),
                            ),
                          ],
                        ),
                      if (detailText != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            detailText,
                            maxLines: InkStrikeText.linesFor(context),
                            overflow: TextOverflow.ellipsis,
                            style: detailStyle,
                          ),
                        ),
                    ],
                  )),
                  if (receipt != null)
                    AppTap(
                      key: ValueKey('item-line-receipt-${item.id}'),
                      hint: l10n.listItemReceiptOpen,
                      onTap: openReceipt,
                      child: Padding(
                        padding: const EdgeInsets.only(
                          top: 2,
                          bottom: MitlistSpacing.sm,
                        ),
                        child: Text(
                          l10n.listItemTickedByReceipt,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          // Quiet as the details; fainter would fail
                          // contrast on a ticked line.
                          style: detailStyle,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (photo != null || photoBytes != null)
            AppTap(
              label: photoFailed
                  ? l10n.listItemRetryPhotoFor(item.name)
                  : l10n.listItemViewPhotoFor(item.name),
              onTap: onPhotoTap,
              child: SizedBox(
                width: 44,
                height: 44,
                child: Center(
                  child: ClipRect(
                    child: SizedBox(
                      width: 32,
                      height: 32,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _thumbnail(context),
                          if (photoFailed)
                            Center(
                              child: AppIcon(
                                name: 'exclamationTriangle',
                                size: 18,
                                color: scheme.error,
                              ),
                            )
                          else if (photoSending)
                            const Center(
                              child: AppSpinner(size: AppSpinnerSize.sm),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (failedToSync)
            Padding(
              padding: const EdgeInsets.only(left: MitlistSpacing.sm),
              child: Semantics(
                label: l10n.listItemFailedSave,
                child: AppIcon(
                  name: 'exclamationTriangle',
                  size: 18,
                  color: scheme.error,
                ),
              ),
            ),
        ],
      ),
    );

    // Taps anywhere on the line (and on the edit controls sharing its
    // group) count as inside the field, so reaching for them does not end
    // the edit first.
    Widget body = TapRegion(
      groupId: tapGroup,
      child: Material(
        color: editing ? scheme.surfaceContainerLow : Colors.transparent,
        child: AppTapAround(
          ink: true,
          onTap: editing ? null : onEdit,
          onRemove: editing ? null : onDelete,
          focusNode: focusNode,
          child: line,
        ),
      ),
    );

    if (onMove case final move?) {
      body = _PlacedLine(onMove: move, drag: !editing, child: body);
    }

    final arrival = lineInk.arrivalName;
    if (arrival != null) {
      body = InkArrival(
        name: arrival,
        ink: lineInk.ink,
        show: true,
        announcement: lineInk.announcement,
        child: body,
      );
    }

    return body;
  }
}

/// How high a line is before it is built: a jump over lines nobody saw yet
/// (`FarReorderableList`) lands where the list has them, and the scrollbar
/// stands where it would had every one been scrolled past. Says what
/// [ListItemLine.build] lays out; test/widgets/list/list_line_ruler_test.dart
/// holds the two together.
class ListLineRuler {
  ListLineRuler(
    this._context, {
    required this.width,
    required this.showPicture,
    required this.currency,
  });

  final BuildContext _context;
  final double width;
  final bool showPicture;
  final String currency;

  late final _l10n = AppLocalizations.of(_context)!;
  late final _locale = Localizations.maybeLocaleOf(_context);
  late final _scaler = MediaQuery.textScalerOf(_context);
  late final _maxLines = InkStrikeText.linesFor(_context);
  late final _factsRoom = MediaQuery.sizeOf(_context).width * 0.4;
  late final _name = _style(Theme.of(_context).textTheme.bodyLarge);
  late final _detail = _style(Theme.of(_context).textTheme.bodySmall);
  late final _nameLine = _measure('x', _name, double.infinity).height;
  late final _detailLine = _measure('x', _detail, double.infinity).height;
  late final _picture = showPicture ? ItemIcon.boxWidth(_context) : 0.0;

  TextStyle _style(TextStyle? style) => DefaultTextStyle.of(_context)
      .style
      .merge((style ?? const TextStyle()).copyWith(height: 1.3));

  double heightOf(
    ListItem item, {
    bool photo = false,
    bool failed = false,
    String? forMeal,
  }) {
    // Only its words and details say how high it is.
    final line = ListItemLine(
      item: item,
      onToggle: (_) {},
      onEdit: () {},
      currency: currency,
      claimed: item.claimedBy != null,
    );
    final room = width -
        MitlistSpacing.sm -
        MitlistSpacing.md -
        MitlistSpacing.space11 -
        _picture -
        (photo ? 44 : 0) -
        (failed ? MitlistSpacing.sm + 18 : 0);
    var height = _nameLine;
    if (_mayWrap(item.name, _name, room - MitlistSpacing.sm - _factsRoom)) {
      final facts = line.facts(locale: _locale?.toString());
      final free = facts == null
          ? room
          : room -
              MitlistSpacing.sm -
              math.min(
                  _factsRoom, _measure(facts, _detail, double.infinity).width);
      height = _measure(
              item.name,
              WholeWords.styleFor(_context, item.name, _name, maxWidth: free),
              free)
          .height;
    }
    final details = failed
        ? _l10n.listItemFailedSave
        : line.details(_l10n, forMeal: forMeal);
    if (details != null) {
      height += 2 +
          (_mayWrap(details, _detail, room)
              ? _measure(details, _detail, room).height
              : _detailLine);
    }
    return math.max(MitlistSpacing.space11, height + 2 * MitlistSpacing.sm);
  }

  /// Whether [text] could need more than one line. Most names are far from
  /// it, and laying one out to see costs more than all else here.
  bool _mayWrap(String text, TextStyle style, double room) {
    var ems = 0.0;
    for (var i = 0; i < text.length; i++) {
      final unit = text.codeUnitAt(i);
      if (unit == 0x0a) return true;
      ems += unit >= 0x250
          ? 1.4
          : unit < 0x5b || unit == 0x6d || unit == 0x77 || unit > 0x7f
              ? 1
              : 0.65;
    }
    return ems * _scaler.scale(style.fontSize ?? 14) > room;
  }

  Size _measure(String text, TextStyle style, double room) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: _maxLines,
      ellipsis: '…',
      locale: _locale,
      textDirection: Directionality.of(_context),
      textScaler: _scaler,
    )..layout(maxWidth: math.max(0, room));
    final size = painter.size;
    painter.dispose();
    return size;
  }
}

/// Where a line sits among the open lines that can be reordered: its place
/// in the reorderable list, and whether it is the first or last open line.
/// Given around the line rather than to it, so a line whose place changed
/// is not built again: only what drags and moves it reads this (plan 072,
/// law 7).
class LinePlace extends InheritedWidget {
  const LinePlace({
    super.key,
    required this.slot,
    required this.first,
    required this.last,
    required super.child,
  });

  /// Index in the reorderable list.
  final int slot;
  final bool first;
  final bool last;

  static LinePlace? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LinePlace>();

  @override
  bool updateShouldNotify(LinePlace old) =>
      old.slot != slot || old.first != first || old.last != last;
}

/// The line's words, which a screen reader presses to edit it, with what a
/// drag does: move it a place up or down.
class _LineWords extends StatelessWidget {
  const _LineWords({
    required this.onMove,
    required this.onOpenReceipt,
    required this.child,
  });

  final ValueChanged<int>? onMove;
  final VoidCallback? onOpenReceipt;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final move = onMove;
    final place = move == null ? null : LinePlace.maybeOf(context);
    return TapWords(
      actions: {
        if (move != null && place != null && !place.first)
          CustomSemanticsAction(label: l10n.listItemMoveUp): () => move(-1),
        if (move != null && place != null && !place.last)
          CustomSemanticsAction(label: l10n.listItemMoveDown): () => move(1),
        if (onOpenReceipt case final open?)
          CustomSemanticsAction(label: l10n.listItemReceiptOpen): open,
      },
      child: child,
    );
  }
}

/// A line that moves: long-press drags it (unless it is being edited), and
/// Alt with an arrow key moves it a place up or down.
class _PlacedLine extends StatelessWidget {
  const _PlacedLine({
    required this.onMove,
    required this.drag,
    required this.child,
  });

  final ValueChanged<int> onMove;
  final bool drag;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final place = LinePlace.maybeOf(context);
    if (place == null) return child;
    // The same widgets while it is edited, so the line under them (and its
    // place in the keyboard's way) is kept.
    return CallbackShortcuts(
      bindings: {
        if (drag && !place.first)
          const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): () =>
              onMove(-1),
        if (drag && !place.last)
          const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true): () =>
              onMove(1),
      },
      child: ReorderableDelayedDragStartListener(
          index: place.slot, enabled: drag, child: child),
    );
  }
}

/// Money's timeline with expense [expenseId] open (plan 072, thread 3).
void openReceiptExpense(BuildContext context, String expenseId) =>
    GoRouter.maybeOf(context)?.goNamed('money',
        queryParameters: {'tab': 'timeline', 'item': expenseId});
