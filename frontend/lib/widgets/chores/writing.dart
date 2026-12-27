import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../../moments/ink.dart';
import '../../moments/pieces/ink_check.dart';
import '../../moments/pieces/ink_marker.dart';
import '../../moments/pieces/marked_words.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../theme/typography.dart';
import '../../utils/keeps_typing.dart';
import '../app_input.dart';
import '../app_tap.dart';
import 'chore_parts.dart' show AtTheEdge;

// What a chore is written down with (ChoreCreationSheet): words on paper
// instead of boxes and headings.

/// A field that is only its words.
InputDecoration bareWords(TextStyle? hint,
        {String? hintText, double pad = 0}) =>
    InputDecoration(
      // A long hint takes its room away with it.
      maintainHintSize: false,
      hintText: hintText,
      hintStyle: hint,
      hintMaxLines: 3,
      filled: false,
      isDense: true,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      contentPadding: EdgeInsets.symmetric(vertical: pad),
    );

/// The words of the sentence a chore's plan is written in.
TextStyle writtenStyle(BuildContext context, {double size = 21}) {
  final theme = Theme.of(context);
  return theme.textTheme.headlineSmall!.copyWith(
    fontSize:
        MitlistTypography.headingSize(MediaQuery.textScalerOf(context), size),
    fontWeight: FontWeight.w600,
    height: 1.24,
    color: theme.colorScheme.onSurface,
  );
}

/// The chore's name, marked as it is typed in the colour of whoever gets the
/// first turn: how it will stand in the note.
class MarkedNameField extends StatelessWidget {
  const MarkedNameField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.marker,
    required this.maxLength,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final MarkerInk marker;
  final int maxLength;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  static const _above = MitlistSpacing.sm;

  /// What a field keeps free for its caret at the end of a line.
  static const _caret = 3.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final style = writtenStyle(context, size: 25);
    final pad = MarkedLines.pad(scaler.scale(style.fontSize!));
    return LayoutBuilder(
      builder: (context, room) => ValueListenableBuilder(
        valueListenable: controller,
        builder: (context, value, field) {
          // Always there, with nothing marked while nothing is written: what
          // stands round a field may not come and go as somebody types.
          final at = value.text.trim().isEmpty
              ? null
              : MarkedLines.of(
                  TextSpan(text: value.text, style: style),
                  maxWidth: room.maxWidth - _caret,
                  scaler: scaler,
                );
          return CustomPaint(
            painter: InkMarkerPainter(
              lines: [
                for (final stroke in at?.strokes() ?? const <Rect>[])
                  stroke.translate(0, _above),
              ],
              ink: marker,
              // One feel of the pen, whatever is typed: a stroke that gets
              // longer, not another one at every letter.
              seed: 7,
              brightness: theme.brightness,
            ),
            child: field,
          );
        },
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: pad),
          child: FieldName(
            hint: hint,
            controller: controller,
            child: TextField(
              key: const ValueKey('chore-name'),
              controller: controller,
              focusNode: focusNode,
              autofocus: autofocus,
              style: style,
              keyboardType: TextInputType.text,
              maxLines: null,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              inputFormatters: [
                oneLine,
                LengthLimitingTextInputFormatter(maxLength),
              ],
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              decoration: bareWords(
                style.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
                hintText: hint,
                pad: _above,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Words that wrap but have no lines of their own.
  static final oneLine = FilteringTextInputFormatter.deny(RegExp(r'[\r\n]+'),
      replacementString: ' ');
}

/// One part of a sentence that can be said differently: its words over a
/// broken line, pressed to choose others. While they are chosen the line is
/// whole and in the accent.
class SentenceBlank extends StatelessWidget {
  const SentenceBlank({
    super.key,
    required this.what,
    required this.words,
    required this.open,
    required this.onTap,
    this.focusNode,
  });

  /// What it says ("How often"), for a screen reader.
  final String what;
  final String words;
  final bool open;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = writtenStyle(context);
    Widget blank = Underlined(
      broken: !open,
      color: open ? theme.colorScheme.primary : theme.colorScheme.outline,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Text(
          words,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: open
              ? style.copyWith(color: MitlistTones.of(context).primaryText)
              : style,
        ),
      ),
    );
    if (_GoesOn.of(context)) {
      blank = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: blank),
          Text(
            ' · ',
            style: style.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      );
    }
    return AppTap(
      onTap: onTap,
      focusNode: focusNode,
      expanded: open,
      label: '$what: $words',
      child: ConstrainedBox(
        // A finger's width, also where the word is short.
        constraints: const BoxConstraints(minWidth: MitlistSpacing.space11),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.xs),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: 1,
            heightFactor: 1,
            child: blank,
          ),
        ),
      ),
    );
  }
}

/// A line under words that can be pressed: broken, or whole.
class Underlined extends StatelessWidget {
  const Underlined({
    super.key,
    required this.color,
    required this.child,
    this.broken = true,
  });

  final Color color;
  final bool broken;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
        foregroundPainter: _UnderlinePainter(color, broken: broken),
        child: child,
      );
}

class _UnderlinePainter extends CustomPainter {
  const _UnderlinePainter(this.color, {required this.broken});

  final Color color;
  final bool broken;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    final y = size.height - 1;
    if (!broken) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      return;
    }
    // Whole dashes from edge to edge, whatever the words are long.
    const dash = 6.0, gap = 4.0;
    final count = ((size.width + gap) / (dash + gap)).round().clamp(1, 400);
    final step = (size.width + gap) / count;
    for (var i = 0; i < count; i++) {
      canvas.drawLine(
          Offset(i * step, y), Offset(i * step + step - gap, y), paint);
    }
  }

  @override
  bool shouldRepaint(_UnderlinePainter old) =>
      old.color != color || old.broken != broken;
}

/// Whether another blank follows this one. The dot between the two is pressed
/// with the first, which may be as short as "All".
class _GoesOn extends InheritedWidget {
  const _GoesOn(this.goesOn, {required super.child});

  final bool goesOn;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_GoesOn>()?.goesOn ?? false;

  @override
  bool updateShouldNotify(_GoesOn old) => old.goesOn != goesOn;
}

/// The blanks of one sentence, a dot between them.
class SentenceLine extends StatelessWidget {
  const SentenceLine({super.key, required this.blanks});

  final List<Widget> blanks;

  @override
  Widget build(BuildContext context) => Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final (i, blank) in blanks.indexed)
            _GoesOn(i < blanks.length - 1, child: blank),
        ],
      );
}

/// A sentence with blanks in it. [words] has a [gap] where each goes.
class WrittenSentence extends StatelessWidget {
  const WrittenSentence({super.key, required this.words, required this.blanks});

  final String words;
  final List<Widget> blanks;

  /// Stands in [words] for the blank at [i].
  static String gap(int i) => String.fromCharCode(_gaps + i);
  static const int _gaps = 0xE000;

  @override
  Widget build(BuildContext context) {
    final style = writtenStyle(context);
    final plain = style.copyWith(
      fontWeight: FontWeight.w500,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      // As wide as a space is.
      spacing: MediaQuery.textScalerOf(context).scale(style.fontSize!) * 0.27,
      children: [
        for (final word in words.split(' '))
          if (word.length == 1 && word.codeUnitAt(0) >= _gaps)
            blanks[word.codeUnitAt(0) - _gaps]
          else
            // The blanks say what they are about.
            ExcludeSemantics(child: Text(word, style: plain)),
      ],
    );
  }
}

/// A subtask as it is written: an empty box and the words beside it. The
/// last one is the line the [next] goes on.
class WrittenPart extends StatelessWidget {
  const WrittenPart({
    super.key,
    required this.title,
    required this.focusNode,
    required this.maxLength,
    required this.onChanged,
    required this.onDone,
    required this.onKey,
    this.ticked = false,
    this.next = false,
  });

  final TextEditingController title;
  final FocusNode focusNode;
  final int maxLength;
  final ValueChanged<String> onChanged;

  /// Return was pressed.
  final VoidCallback onDone;
  final KeyEventResult Function(KeyEvent event) onKey;
  final bool ticked;
  final bool next;

  /// Over and under the words.
  static const _pad = 10.0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyLarge;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: IgnorePointer(
            child: AnimatedOpacity(
              duration:
                  MitlistAnimations.resolve(context, MitlistAnimations.micro),
              opacity: next ? 0.45 : 1,
              // Beside the first line, however large its words are.
              child: Padding(
                padding: EdgeInsets.only(top: _beside(context, style)),
                child: AtTheEdge(
                  child: InkCheck(
                    value: ticked,
                    hand: InkHand.plain,
                    ink: theme.colorScheme.onSurfaceVariant,
                    own: false,
                    animate: false,
                  ),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: (_, event) => onKey(event),
            child: FieldName(
              name: l10n.choreDetailNewSubtask,
              controller: title,
              child: TextField(
                controller: title,
                focusNode: focusNode,
                style: style,
                keyboardType: TextInputType.text,
                maxLines: null,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: keepsTyping(TextInputAction.next),
                inputFormatters: [LengthLimitingTextInputFormatter(maxLength)],
                onChanged: onChanged,
                onSubmitted: (_) => onDone(),
                // Where it goes from here is said by [onDone].
                onEditingComplete: () {},
                decoration: bareWords(
                  style?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  hintText: next ? l10n.choreDetailNewSubtask : null,
                  pad: _pad,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// How far a box of a finger's height goes down to stand beside the first
/// line written in [style].
double _beside(BuildContext context, TextStyle? style) {
  final size = style?.fontSize ?? 16;
  final line =
      MediaQuery.textScalerOf(context).scale(size) * (style?.height ?? 1.5);
  return math.max(0, WrittenPart._pad + (line - MitlistSpacing.space11) / 2);
}

/// A line that has just been added to the note settles under the others.
class Arriving extends StatelessWidget {
  const Arriving({super.key, required this.child, this.arrives = true});

  final Widget child;

  /// Off for what was there from the start.
  final bool arrives;

  @override
  Widget build(BuildContext context) {
    if (!arrives || !MitlistAnimations.enabled(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: MitlistAnimations.fast,
      curve: MitlistAnimations.easeEnter,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child:
            Transform.translate(offset: Offset(0, -6 * (1 - t)), child: child),
      ),
      child: child,
    );
  }
}
