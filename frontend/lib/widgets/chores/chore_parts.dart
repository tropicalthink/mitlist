import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/chore_models.dart';
import '../../moments/line_ink.dart';
import '../../moments/pieces/ink_check.dart';
import '../../moments/pieces/ink_strike_text.dart';
import '../../moments/pieces/ink_stroke.dart';
import '../../theme/spacing.dart';
import '../../utils/chore_words.dart';
import '../../utils/keeps_typing.dart';
import '../app_icon.dart';
import '../app_input.dart';
import '../app_tap.dart';

/// The subtasks of a chore, ticked with the pen of whoever does them: under
/// the note's sentence, and in the turn's sheet. [parts] are the
/// household's as they are now, so a housemate's tick is drawn here as it
/// is made.
class ChoreParts extends StatefulWidget {
  const ChoreParts({
    super.key,
    required this.parts,
    required this.people,
    required this.onTick,
    this.onDelete,
    this.noteOf,
    this.style,
  });

  final List<ChoreSubtask> parts;
  final ChorePeople people;

  /// A subtask was pressed. [all] says that this ticks the last one.
  final void Function(ChoreSubtask part, bool ticked, {required bool all})
      onTick;
  final ValueChanged<ChoreSubtask>? onDelete;

  /// What there is to say about one of them, under its words.
  final String? Function(ChoreSubtask part)? noteOf;
  final TextStyle? style;

  @override
  State<ChoreParts> createState() => _ChorePartsState();
}

class _ChorePartsState extends State<ChoreParts> {
  /// What was pressed here, until the device's copy says the same.
  final _pressed = <String, bool>{};

  bool _ticked(ChoreSubtask part) => _pressed[part.id] ?? part.completed;

  @override
  void didUpdateWidget(ChoreParts oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_pressed.isEmpty || identical(oldWidget.parts, widget.parts)) return;
    final now = {for (final part in widget.parts) part.id: part.completed};
    _pressed.removeWhere((id, ticked) => now[id] != !ticked);
  }

  void _press(ChoreSubtask part) {
    final ticked = !_ticked(part);
    setState(() => _pressed[part.id] = ticked);
    widget.onTick(part, ticked, all: ticked && widget.parts.every(_ticked));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final style = widget.style ?? theme.textTheme.bodyLarge;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final part in widget.parts)
          Builder(
            key: ValueKey('chore-part-${part.id}'),
            builder: (context) {
              final ticked = _ticked(part);
              final note = ticked ? null : widget.noteOf?.call(part);
              final by = part.completed && part.tickedBy != null
                  ? part.tickedBy
                  : widget.people.me;
              final ink = LineInk.of(
                makerId: by,
                meId: widget.people.me,
                roster: widget.people.names.keys,
                former: widget.people.former,
                theme: theme,
                own: _pressed.containsKey(part.id),
              );
              return Row(
                children: [
                  Expanded(
                    child: AppTap(
                      button: false,
                      checked: ticked,
                      label: note == null ? part.title : '${part.title}, $note',
                      hint: ticked
                          ? l10n.choreDetailSubtaskMarkNotDone
                          : l10n.choreDetailSubtaskMarkDone,
                      onTap: () => _press(part),
                      child: Row(
                        children: [
                          // The words press it as well as the box.
                          IgnorePointer(
                            child: AtTheEdge(
                              child: InkCheck(
                                value: ticked,
                                hand: ink.hand,
                                ink: ink.ink,
                                own: ink.own,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  vertical: MitlistSpacing.sm),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  InkStrikeText(
                                    text: part.title,
                                    struck: ticked,
                                    style: style,
                                    hand: ink.hand,
                                    ink: ink.ink,
                                    delay: InkStroke.strokeTime(1) * 0.5,
                                    maxLines: InkStrikeText.linesFor(context),
                                  ),
                                  if (note != null)
                                    Text(
                                      note,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                              color: theme.colorScheme
                                                  .onSurfaceVariant),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (widget.onDelete case final delete?)
                    IconButton(
                      icon: AppIcon(
                        name: 'xMark',
                        size: 20,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      tooltip: l10n.choreDetailDeleteSubtask,
                      onPressed: () => delete(part),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }
}

/// A box with room round it for a finger, set so that the box itself starts
/// where the words of the page do.
class AtTheEdge extends StatelessWidget {
  const AtTheEdge({super.key, required this.child});

  final Widget child;

  static const _room = MitlistSpacing.space11;

  /// [InkCheck]'s own size.
  static const _box = 22.0;
  static const _outside = (_room - _box) / 2;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: _room - _outside,
        height: _room,
        child: OverflowBox(
          alignment: AlignmentDirectional.centerEnd,
          maxWidth: _room,
          child: child,
        ),
      );
}

/// One more subtask, written right under the others: Return adds it and is
/// ready for the next.
class ChorePartField extends StatefulWidget {
  const ChorePartField({
    super.key,
    required this.onAdd,
    this.autofocus = false,
    this.style,
  });

  final ValueChanged<String> onAdd;
  final bool autofocus;
  final TextStyle? style;

  @override
  State<ChorePartField> createState() => _ChorePartFieldState();
}

class _ChorePartFieldState extends State<ChorePartField> {
  final _title = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _add(String _) {
    final title = _title.text.trim();
    if (title.isEmpty) return FocusScope.of(context).unfocus();
    _title.clear();
    widget.onAdd(title);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final style = widget.style ?? theme.textTheme.bodyLarge;
    return Row(
      children: [
        AtTheEdge(
          child: Center(child: AppIcon(name: 'plus', size: 22, color: muted)),
        ),
        Expanded(
          child: FieldName(
            name: l10n.choreDetailNewSubtask,
            controller: _title,
            child: TextField(
              controller: _title,
              autofocus: widget.autofocus,
              style: style,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: keepsTyping(),
              onSubmitted: _add,
              // Keeps the focus.
              onEditingComplete: () {},
              decoration: InputDecoration(
                hintText: l10n.choreDetailNewSubtask,
                hintStyle: style?.copyWith(color: muted),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding:
                    const EdgeInsets.symmetric(vertical: MitlistSpacing.space3),
                isDense: true,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
