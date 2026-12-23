import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/grocery_provider.dart';
import '../../providers/list_provider.dart' show grocerySeedProvider;
import '../../services/scan/grocery_suggestion_service.dart';
import '../../services/scan/resolution/string_sim.dart' show normaliseText;
import '../../services/scan/resolve_result.dart';
import '../../services/scan/scan_models.dart';
import '../../theme/spacing.dart';
import '../../theme/typography.dart';
import '../../utils/list_composer_parser.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_input.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/chip.dart';
import 'scan_choices.dart';
import 'scan_photo.dart';

/// A line of the paper and what is made of it.
class ScanLine {
  ScanLine(this.read, {this.next})
      : place = placeOf(read),
        choices = scanChoices(read, next: next?.read) {
    if (!asks) says = choices.firstOrNull;
  }

  /// One the scan left out: crossed out, or print around the list.
  ScanLine.leftOut(this.read)
      : place = placeOf(read),
        next = null,
        choices = scanChoices(read);

  /// One the person points at on the photo, or adds.
  ScanLine.added(String id, this.place)
      : read = GroceryPrediction(id: id, rawText: '', displayName: ''),
        next = null,
        choices = [];

  /// One of [toJson].
  factory ScanLine.fromJson(List json, {ScanLine? next}) {
    final [
      String id,
      String raw,
      String? name,
      String shown,
      String? item,
      num quantity,
      String unit,
      int level,
      int mark,
      Object? place,
      List others,
      List? says,
      bool withNext,
      bool byHand,
      bool refused,
    ] = json;
    final line = raw.isEmpty
        ? ScanLine.added(id, decodePlace(place))
        : ScanLine(
            GroceryPrediction(
              id: id,
              rawText: raw,
              itemName: name,
              displayName: shown,
              canonicalItemId: item,
              quantity: quantity.toDouble(),
              unit: unit,
              confidenceLevel: ConfidenceLevel.values[level],
              markStatus: MarkStatus.values[mark],
              place: decodePlace(place),
              alternatives: [
                for (final [String name, String? item] in others.cast<List>())
                  ResolveAlternative(displayName: name, canonicalItemId: item),
              ],
            ),
            next: next);
    line
      ..byHand = byHand
      ..refused = refused
      ..says = null;
    if (says == null) return line;
    final said = ScanChoice([
      for (final [String name, num quantity, String unit, String? item]
          in says.cast<List>())
        ScanThing(name,
            quantity: quantity.toDouble(), unit: unit, canonicalItemId: item),
    ], withNext: withNext);
    line.says = said;
    final at = line.choices.indexWhere((c) => c.shown == said.shown);
    line.choices =
        at < 0 ? [said, ...line.choices] : ([...line.choices]..[at] = said);
    return line;
  }

  /// What was read and what the person made of it, for [ScanLine.fromJson].
  List<Object?> toJson() => [
        read.id,
        read.rawText,
        read.itemName,
        read.displayName,
        read.canonicalItemId,
        read.quantity,
        read.unit,
        read.confidenceLevel.index,
        read.markStatus.index,
        if (place case final at?) encodePlace(at) else null,
        [
          for (final other in read.alternatives)
            [other.displayName, other.canonicalItemId],
        ],
        if (says case final says?)
          [
            for (final t in says.things)
              [t.name, t.quantity, t.unit, t.canonicalItemId],
          ]
        else
          null,
        says?.withNext ?? false,
        byHand,
        refused,
      ];

  final GroceryPrediction read;
  final OcrPlace? place;

  /// The line behind it in the same row, which may be the rest of it.
  final ScanLine? next;
  List<ScanChoice> choices;

  /// What goes on the list. Null: nothing.
  ScanChoice? says;

  /// Picked or typed here, not only read.
  bool byHand = false;

  /// Taken out by the person.
  bool refused = false;

  final key = GlobalKey();

  bool get isAdded => read.rawText.isEmpty;

  /// Read so badly that it is more often wrong than right: it goes on the list
  /// only once the person says what it is.
  bool get asks =>
      !isAdded &&
      read.markStatus == MarkStatus.normal &&
      read.confidenceLevel == ConfidenceLevel.ask;

  void say(ScanChoice? choice) {
    // The rest of a word that was written in two pieces goes with it, and
    // stands for itself again when it does not.
    final had = says?.withNext ?? false, has = choice?.withNext ?? false;
    if (had != has) {
      next?.says = has || next!.asks ? null : next!.choices.firstOrNull;
    }
    byHand = choice != null;
    refused = choice == null && !asks;
    if (choice != null) {
      final at = choices.indexWhere((c) => c.shown == choice.shown);
      if (at < 0) {
        choices = [choice, ...choices];
      } else if (choice.things.last.canonicalItemId == null) {
        // Typed out what was read already.
        says = choices[at];
        return;
      } else {
        choices = [...choices]..[at] = choice;
      }
    }
    says = choice;
  }

  /// Back on the list as it was.
  void putBack() {
    says = choices.firstOrNull;
    refused = false;
  }
}

/// What a person typed, taken apart as the add line does.
ScanChoice? typedChoice(String text, {String? canonicalItemId}) {
  final things = [
    for (final item in splitComposerItems(text))
      if (parseComposerItem(item) case final p when p.name.isNotEmpty)
        ScanThing(p.name, quantity: p.quantity, unit: p.unit),
  ];
  if (things.isEmpty) return null;
  if (canonicalItemId != null) {
    final last = things.removeLast();
    things.add(ScanThing(last.name,
        quantity: last.quantity,
        unit: last.unit,
        canonicalItemId: canonicalItemId));
  }
  return ScanChoice(things);
}

/// A line in the check: its piece of the photo, and beside it what goes on the
/// list. One the scanner could not read stands open with the ways to read it;
/// any other opens with a tap.
class ScanLineRow extends StatelessWidget {
  const ScanLineRow({
    super.key,
    required this.line,
    required this.number,
    required this.image,
    required this.groupId,
    required this.editing,
    required this.onEdit,
    required this.onSay,
    required this.onLeaveOut,
    required this.onPutBack,
    required this.field,
    this.note,
  });

  final ScanLine line;

  /// Its place on the paper, from 1.
  final int number;
  final ui.Image? image;
  final String groupId;
  final bool editing;
  final VoidCallback onEdit;
  final ValueChanged<ScanChoice?> onSay;
  final VoidCallback onLeaveOut, onPutBack;

  /// What stands in the row while it is typed in.
  final Widget Function() field;

  /// What the add will do with it, where that is not simply adding it.
  final String? note;

  static const _open = 52.0, _settled = 40.0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final place = line.place;
    final image = this.image;
    ScanPiece? piece(double height) => place == null || image == null
        ? null
        : ScanPiece(
            image: image,
            at: place,
            maxHeight: height,
            label: l10n.scanCheckPiece(number),
          );

    final Widget content;
    if (editing || line.asks) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (piece(_open) case final piece?) ...[
            Align(alignment: AlignmentDirectional.centerStart, child: piece),
            const SizedBox(height: MitlistSpacing.sm),
          ],
          if (editing) field() else _choices(context, l10n),
        ],
      );
    } else {
      content = LayoutBuilder(builder: (context, box) {
        final photo = piece(_settled);
        final half = (box.maxWidth - MitlistSpacing.space11) * 0.5;
        final beside = photo != null &&
            MediaQuery.textScalerOf(context).scale(10) < 14 &&
            ScanPiece.heightIn(half - MitlistSpacing.sm, _settled, place!) >=
                ScanPiece.kReadable;
        return Row(
          children: [
            Expanded(
              child: AppTapAround(
                onTap: onEdit,
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(minHeight: MitlistSpacing.space11),
                  child: beside
                      ? Row(children: [
                          SizedBox(
                            width: half - MitlistSpacing.sm,
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: photo,
                            ),
                          ),
                          const SizedBox(width: MitlistSpacing.sm),
                          Expanded(child: _words(context, l10n)),
                        ])
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (photo != null) ...[
                              photo,
                              const SizedBox(height: MitlistSpacing.xs),
                            ],
                            _words(context, l10n),
                          ],
                        ),
                ),
              ),
            ),
            line.says == null
                ? IconButton(
                    tooltip: l10n.scanCheckPutBack(_name),
                    onPressed: onPutBack,
                    icon: const AppIcon(name: 'plus'),
                  )
                : IconButton(
                    tooltip: l10n.scanReviewRemoveItem(_name),
                    onPressed: onLeaveOut,
                    icon: AppIcon(
                      name: 'xMark',
                      size: 18,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
          ],
        );
      });
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom:
              BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
            vertical: editing || line.asks
                ? MitlistSpacing.space3
                : MitlistSpacing.xs),
        child: content,
      ),
    );
  }

  String get _name => (line.says ?? line.choices.firstOrNull)?.label ?? '';

  Widget _choices(BuildContext context, AppLocalizations l10n) => Semantics(
        container: true,
        explicitChildNodes: true,
        label: l10n.scanCheckWhat(number),
        child: Wrap(
          spacing: MitlistSpacing.sm,
          runSpacing: MitlistSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final choice in line.choices)
              AppChip(
                label: choice.shown,
                selected: identical(choice, line.says),
                onSelected: (on) => onSay(on ? choice : null),
              ),
            AppChip(
              label: l10n.scanCheckType,
              leading: const AppIcon(name: 'editOutline', size: 16),
              onSelected: (_) => onEdit(),
            ),
          ],
        ),
      );

  Widget _words(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final says = line.says;
    final shown = says ?? line.choices.firstOrNull;
    final amount = shown?.things.length == 1 ? shown!.things.single.amount : '';
    return TapWords(
      hint: l10n.scanReviewEditItem,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(children: [
              TextSpan(text: _name),
              if (amount.isNotEmpty)
                TextSpan(
                  text: '  $amount',
                  style: MitlistTypography.figure(color: muted),
                ),
            ]),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: says == null ? muted : null,
              decoration: says == null &&
                      (line.refused ||
                          line.read.markStatus == MarkStatus.crossedOut)
                  ? TextDecoration.lineThrough
                  : null,
            ),
          ),
          if (note case final note? when says != null)
            Text(
              note,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
        ],
      ),
    );
  }
}

/// The add line inside a row: the other ways to read it stand over the words
/// until something is typed, then what begins like it.
class ScanLineField extends ConsumerStatefulWidget {
  const ScanLineField({
    super.key,
    required this.line,
    required this.groupId,
    required this.lang,
    required this.controller,
    required this.onDone,
  });

  final ScanLine line;
  final String groupId;

  /// The language of the paper, which is what the chips speak.
  final String lang;

  /// The page's own, so what is typed outlives a turned phone and goes along
  /// when the list is added.
  final TextEditingController controller;
  final ValueChanged<ScanChoice?> onDone;

  @override
  ConsumerState<ScanLineField> createState() => _ScanLineFieldState();
}

class _ScanLineFieldState extends ConsumerState<ScanLineField> {
  final _focus = FocusNode();
  late final String _before = widget.controller.text;
  List<GrocerySuggestion> _found = const [];
  Timer? _wait;
  var _asked = 0;

  bool get _untouched => widget.controller.text == _before;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _wait?.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _changed(String text) {
    _wait?.cancel();
    setState(() {});
    _wait = Timer(const Duration(milliseconds: 120), () => _find(text));
  }

  Future<void> _find(String text) async {
    final mine = ++_asked;
    var found = const <GrocerySuggestion>[];
    try {
      await ref.read(grocerySeedProvider.future);
      found = await ref.read(grocerySuggestionServiceProvider).suggest(
            composerQuery(text),
            widget.groupId,
            suggestionContext: GrocerySuggestionContext.shoppingList,
            lang: widget.lang,
            limit: 6,
          );
    } catch (_) {
      // Without suggestions the words typed still count.
    }
    if (mounted && mine == _asked) setState(() => _found = found);
  }

  /// The chips over the field, and what a tap on each says.
  List<(String, VoidCallback)> get _chips {
    final readings = widget.line.choices;
    if (_untouched) {
      return [
        for (final choice in readings)
          (choice.shown, () => widget.onDone(choice)),
      ];
    }
    final typed = normaliseText(composerQuery(widget.controller.text));
    final seen = <String>{};
    return [
      for (final choice in readings)
        if (typed.isNotEmpty &&
            normaliseText(choice.label).startsWith(typed) &&
            seen.add(normaliseText(choice.label)))
          (choice.label, () => widget.onDone(choice)),
      for (final item in _found)
        if (seen.add(normaliseText(item.inTheirWords)))
          (
            item.inTheirWords,
            () => widget.onDone(typedChoice(
                  composerWithName(widget.controller.text, item.inTheirWords),
                  canonicalItemId: item.canonicalItemId,
                )),
          ),
    ];
  }

  /// Done with the words as they stand says they are right.
  void _done() => widget.onDone(_untouched
      ? widget.line.says ?? widget.line.choices.firstOrNull
      : typedChoice(widget.controller.text));

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final chips = _chips;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // As high without chips as with them: nothing jumps while typing.
        SizedBox(
          height: MitlistSpacing.space11,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: chips.length,
            separatorBuilder: (_, __) =>
                const SizedBox(width: MitlistSpacing.sm),
            itemBuilder: (_, i) =>
                AppChip(label: chips[i].$1, onSelected: (_) => chips[i].$2()),
          ),
        ),
        const SizedBox(height: MitlistSpacing.sm),
        AppInput(
          controller: widget.controller,
          focusNode: _focus,
          semanticLabel: l10n.scanCheckWhatField,
          textInputAction: TextInputAction.done,
          onChanged: _changed,
          onSubmitted: (_) => _done(),
          suffixIcon: IconButton(
            tooltip: l10n.commonDone,
            onPressed: _done,
            icon: const AppIcon(name: 'check'),
          ),
        ),
      ],
    );
  }
}
