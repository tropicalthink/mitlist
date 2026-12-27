import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../theme/typography.dart';
import '../animated_check_toggle.dart';
import '../app_icon.dart';
import '../app_input.dart';
import '../app_tap.dart';
import 'writing.dart' show bareWords;

// What can be chosen over the button of the sheet a chore is written down
// in, beside the app's own chips.

/// Chips in one line that goes on past the edge.
class SideScroll extends StatelessWidget {
  const SideScroll({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.lg),
        child: Row(
          spacing: MitlistSpacing.sm,
          children: children,
        ),
      );
}

/// A day of the week, as wide as a finger and no wider than its place in a
/// line of seven.
class DayChip extends StatelessWidget {
  const DayChip({
    super.key,
    required this.label,
    required this.name,
    required this.selected,
    required this.onTap,
  });

  final String label;

  /// The whole word, for a screen reader.
  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AppTap(
      onTap: onTap,
      selected: selected,
      label: name,
      child: Container(
        height: MitlistSpacing.space11,
        constraints: const BoxConstraints(minWidth: MitlistSpacing.space10),
        margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.xs),
        decoration: BoxDecoration(
          color: selected ? scheme.onSurface : scheme.surface,
          borderRadius:
              const BorderRadius.all(Radius.circular(MitlistTheme.radiusFull)),
          border: Border.fromBorderSide(BorderSide(
            color: selected ? scheme.onSurface : scheme.outline,
          )),
        ),
        child: Center(
          widthFactor: 1,
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.fade,
            style: theme.textTheme.labelMedium?.copyWith(
              color: selected ? scheme.surface : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

/// "− 3 +". Held down it goes on by itself.
class CountStepper extends StatefulWidget {
  const CountStepper({
    super.key,
    required this.count,
    required this.what,
    required this.words,
    required this.onChanged,
  });

  final int count;

  /// What is counted ("Every how many"), and what the count means ("Every 3
  /// weeks"), for a screen reader.
  final String what;
  final String words;
  final ValueChanged<int> onChanged;

  static const most = 365;

  @override
  State<CountStepper> createState() => _CountStepperState();
}

class _CountStepperState extends State<CountStepper> {
  Timer? _held;

  @override
  void dispose() {
    _held?.cancel();
    super.dispose();
  }

  void _step(int by) {
    final next = widget.count + by;
    if (next < 1 || next > CountStepper.most) return _letGo();
    widget.onChanged(next);
  }

  void _hold(int by) {
    _held?.cancel();
    _held = Timer(const Duration(milliseconds: 420), () {
      _held =
          Timer.periodic(const Duration(milliseconds: 90), (_) => _step(by));
    });
  }

  void _letGo() => _held?.cancel();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    Widget button(String icon, String label, int by, {required bool on}) =>
        Listener(
          onPointerDown: on ? (_) => _hold(by) : null,
          onPointerUp: (_) => _letGo(),
          onPointerCancel: (_) => _letGo(),
          child: AppTap(
            onTap: on ? () => _step(by) : null,
            label: label,
            child: Container(
              width: MitlistSpacing.space11,
              height: MitlistSpacing.space11,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                    color: on ? scheme.outline : scheme.outlineVariant),
              ),
              child: Center(
                child: AppIcon(
                  name: icon,
                  size: 18,
                  color: on ? scheme.onSurface : scheme.outline,
                ),
              ),
            ),
          ),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button('minus', l10n.listItemOneLess, -1, on: widget.count > 1),
        Semantics(
          label: '${widget.what}: ${widget.words}',
          liveRegion: true,
          excludeSemantics: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: MitlistSpacing.space10),
            child: Text(
              '${widget.count}',
              textAlign: TextAlign.center,
              style: MitlistTypography.figure(color: scheme.onSurface),
            ),
          ),
        ),
        button('plus', l10n.listItemOneMore, 1,
            on: widget.count < CountStepper.most),
      ],
    );
  }
}

/// A new zone, named where the others stand.
class NewZoneField extends StatefulWidget {
  const NewZoneField(
      {super.key, required this.hint, this.name, required this.onDone});

  final String hint;

  /// What is named, for a screen reader; a zone when null.
  final String? name;

  /// Return, or somewhere else pressed; empty when there is to be none.
  final ValueChanged<String> onDone;

  @override
  State<NewZoneField> createState() => _NewZoneFieldState();
}

class _NewZoneFieldState extends State<NewZoneField> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = theme.textTheme.labelMedium?.copyWith(
      color: scheme.onSurface,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Container(
            constraints: const BoxConstraints(
              minHeight: MitlistSpacing.space11,
              minWidth: MitlistSpacing.space16 * 2,
            ),
            padding:
                const EdgeInsets.symmetric(horizontal: MitlistSpacing.space3),
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.all(
                  Radius.circular(MitlistTheme.radiusFull)),
              border: Border.all(color: scheme.primary, width: 2),
            ),
            child: IntrinsicWidth(
              child: FieldName(
                name: widget.name ?? l10n.sheetGroupSettingsAddZone,
                controller: _name,
                child: TextField(
                  controller: _name,
                  autofocus: true,
                  style: style,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [LengthLimitingTextInputFormatter(40)],
                  onSubmitted: widget.onDone,
                  decoration: bareWords(
                    style?.copyWith(color: scheme.onSurfaceVariant),
                    hintText: widget.hint,
                    pad: MitlistSpacing.space3,
                  ),
                ),
              ),
            ),
          ),
        ),
        ValueListenableBuilder(
          valueListenable: _name,
          builder: (context, value, _) => value.text.trim().isEmpty
              ? const SizedBox.shrink()
              : AppTap(
                  onTap: () => widget.onDone(_name.text),
                  label: l10n.commonAdd,
                  child: SizedBox.square(
                    dimension: MitlistSpacing.space11,
                    child: Center(
                      child: AppIcon(
                        name: 'plus',
                        size: 18,
                        color: MitlistTones.of(context).primaryText,
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

/// One choice with a line that says what it does: one of several (a ring),
/// or on and off (a box).
class ChoiceRow extends StatelessWidget {
  const ChoiceRow({
    super.key,
    required this.title,
    required this.hint,
    required this.chosen,
    required this.onTap,
    this.oneOf = false,
  });

  final String title;
  final String hint;
  final bool chosen;
  final VoidCallback onTap;
  final bool oneOf;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AppTap(
      button: oneOf,
      selected: oneOf ? chosen : null,
      checked: oneOf ? null : chosen,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: MitlistSpacing.space12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
          child: Row(
            children: [
              ExcludeFocus(
                child: ExcludeSemantics(
                  child: IgnorePointer(
                    child: SizedBox.square(
                      dimension: MitlistSpacing.lg,
                      child: oneOf
                          ? Center(child: _Ring(chosen: chosen))
                          : OverflowBox(
                              maxWidth: MitlistSpacing.space11,
                              maxHeight: MitlistSpacing.space11,
                              child: AnimatedCheckToggle(
                                value: chosen,
                                onChanged: (_) {},
                              ),
                            ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: MitlistSpacing.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleSmall),
                    Text(
                      hint,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Ring extends StatelessWidget {
  const _Ring({required this.chosen});

  final bool chosen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = MitlistTones.of(context).primaryText;
    return Container(
      width: 20,
      height: 20,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: chosen ? accent : scheme.outline, width: 2),
      ),
      child: chosen
          ? DecoratedBox(
              decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
            )
          : null,
    );
  }
}
