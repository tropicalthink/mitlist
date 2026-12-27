import 'package:flutter/material.dart';

import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../widgets/item_icon.dart';
import '../../widgets/list/list_quiet_line.dart';
import '../ink.dart';
import '../pen.dart';
import 'ink_stroke.dart';

/// The Closed line (plan 072, tier 2): when a whole is finished, one ink
/// line is drawn under it in the hand of whoever finished it, and then one
/// line of words, past tense, real numbers ([text]). Built on
/// [ListQuietLine], so it sits on a list's own columns and carries at most
/// one next step ([actionLabel]).
///
/// The words are rare (the director's words budget): without [text] only
/// the underline is drawn, and [fallbackText] (the screen's own plain
/// words, like "All checked off") stands in, without motion of its own.
class ClosingLine extends StatefulWidget {
  const ClosingLine({
    super.key,
    required this.hand,
    required this.ink,
    this.text,
    this.fallbackText,
    this.actionLabel,
    this.onAction,
    this.play = true,
    this.speed = 1,
    this.pictures = true,
    this.icon = 'checkCircle',
    this.indented = true,
  });

  final InkHand hand;
  final Color ink;

  /// The moment's words, when the director let it speak.
  final String? text;

  /// What the line says when the moment does not speak.
  final String? fallbackText;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Draw the underline now (false: already drawn, as on a later visit).
  final bool play;
  final double speed;
  final bool pictures;
  final String? icon;

  /// On a list's own columns; else the line and its words start at the edge,
  /// under a text (there it has no [icon] and no [actionLabel]).
  final bool indented;

  @override
  State<ClosingLine> createState() => _ClosingLineState();
}

class _ClosingLineState extends State<ClosingLine> {
  late bool _drawn = !widget.play;
  late bool _wordsIn = !widget.play;

  @override
  void initState() {
    super.initState();
    if (widget.play) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _drawn = true);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final motion = widget.play && MitlistAnimations.enabled(context);
    final words = widget.text ?? widget.fallbackText;
    final indent = !widget.indented
        ? 0.0
        : MitlistSpacing.sm +
            MitlistSpacing.space11 +
            (widget.pictures ? ItemIcon.boxWidth(context) : 0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.only(
            start: indent,
            end: MitlistSpacing.md,
          ),
          child: SizedBox(
            height: MitlistSpacing.md,
            child: InkStroke(
              kind: StrokeKind.underline,
              drawn: _drawn,
              hand: widget.hand,
              ink: widget.ink,
              strength: InkColor.faint,
              animate: motion,
              speed: widget.speed,
              onLifted: () {
                if (mounted && !_wordsIn) setState(() => _wordsIn = true);
              },
            ),
          ),
        ),
        if (words != null)
          AnimatedOpacity(
            opacity: _wordsIn || !motion ? 1 : 0,
            duration: motion ? MitlistAnimations.medium : Duration.zero,
            child: widget.indented
                ? ListQuietLine(
                    text: words,
                    icon: widget.icon,
                    pictures: widget.pictures,
                    actionLabel: widget.actionLabel,
                    onAction: widget.onAction,
                  )
                : Text(
                    words,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
          ),
      ],
    );
  }
}
