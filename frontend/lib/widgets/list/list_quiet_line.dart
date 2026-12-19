import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show OrdinalSortKey;

import '../../l10n/app_localizations.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../app_button.dart';
import '../app_icon.dart';
import '../item_icon.dart';

/// One quiet line under a list: a sentence, one action (and maybe a quieter
/// second one) and, when it can be put away, a dismiss. What the first run
/// says in place of dialogs and checklists (D-79): who to share the list
/// with, saving the account, hearing about a housemate's changes.
///
/// It sits on the list's own columns: the icon (or an avatar) in the
/// checkboxes' column, the words and the buttons on the item names' column
/// ([pictures] when the list draws item pictures), the dismiss in the
/// trailing column. Off a list ([inList] false, Home) it starts at its
/// parent's edge instead.
///
/// It does not animate itself: whoever shows and hides it moves it
/// ([QuietLineSlot]), so arriving and leaving are one motion.
class ListQuietLine extends StatelessWidget {
  const ListQuietLine({
    super.key,
    required this.text,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
    this.answerLabel,
    this.onAnswer,
    this.onDismiss,
    this.icon,
    this.leading,
    this.pictures = true,
    this.inList = true,
    this.primary = false,
  });

  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// A second, quieter choice on the same line ("Show a code").
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  /// A plain answer that settles the ask for good ("Just me"), quiet like
  /// [secondaryLabel] and after it.
  final String? answerLabel;
  final VoidCallback? onAnswer;
  final VoidCallback? onDismiss;
  final String? icon;

  /// Drawn before the sentence instead of [icon] (an avatar).
  final Widget? leading;

  /// The list draws item pictures, so its names start one picture further in.
  final bool pictures;

  /// Under a list's rows (their columns) rather than in a padded section.
  final bool inList;

  /// The screen's moment (sharing the list in a household of one): the
  /// sentence reads at full strength and the action is the screen's one
  /// solid button.
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    final style = (primary ? textTheme.bodyLarge : textTheme.bodyMedium)
        ?.copyWith(color: primary ? scheme.onSurface : scheme.onSurfaceVariant);
    final fontSize = style?.fontSize ?? 14;
    final lineHeight = scaler.scale(fontSize) * (style?.height ?? 1.4);
    // The first line of words, the icon and the dismiss share one middle,
    // as a row's checkbox and name do.
    final rowHeight =
        lineHeight + 2 * MitlistSpacing.sm < MitlistSpacing.space11
            ? MitlistSpacing.space11
            : lineHeight + 2 * MitlistSpacing.sm;
    final gutter = inList
        ? MitlistSpacing.space11 + (pictures ? ItemIcon.boxWidth(context) : 0)
        : null;
    final mark = leading ??
        (icon == null
            ? null
            : AppIcon(name: icon!, size: 20, color: scheme.onSurfaceVariant));

    final hasActions =
        actionLabel != null || secondaryLabel != null || answerLabel != null;
    final words = Padding(
      padding: EdgeInsets.only(top: (rowHeight - lineHeight) / 2),
      // No line cap: the line sits in the list's scroll view, and an ask
      // cut short at a large text size loses what its button does.
      child: Text(text, style: style),
    );
    final actions = !hasActions
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: MitlistSpacing.sm),
            child: Wrap(
              spacing: MitlistSpacing.sm,
              runSpacing: MitlistSpacing.sm,
              children: [
                if (actionLabel != null)
                  AppButton(
                    text: actionLabel!,
                    variant: primary
                        ? AppButtonVariant.solid
                        : AppButtonVariant.outline,
                    color: primary
                        ? AppButtonColor.primary
                        : AppButtonColor.neutral,
                    size: AppButtonSize.sm,
                    onPressed: onAction,
                  ),
                if (secondaryLabel != null)
                  AppButton(
                    text: secondaryLabel!,
                    variant: AppButtonVariant.ghost,
                    color: AppButtonColor.neutral,
                    size: AppButtonSize.sm,
                    onPressed: onSecondary,
                  ),
                if (answerLabel != null)
                  AppButton(
                    text: answerLabel!,
                    variant: AppButtonVariant.ghost,
                    color: AppButtonColor.neutral,
                    size: AppButtonSize.sm,
                    onPressed: onAnswer,
                  ),
              ],
            ),
          );

    final lead = gutter ?? (mark == null ? 0.0 : 20.0 + MitlistSpacing.sm);
    final dismiss = onDismiss == null
        ? null
        : SizedBox(
            width: MitlistSpacing.space11,
            height: rowHeight,
            child: Center(
              child: IconButton(
                icon: AppIcon(
                  name: 'xMark',
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
                tooltip: l10n.commonDismiss,
                onPressed: onDismiss,
                constraints: const BoxConstraints.tightFor(
                  width: MitlistSpacing.space11,
                  height: MitlistSpacing.space11,
                ),
                padding: EdgeInsets.zero,
              ),
            ),
          );

    // One stop for a screen reader, read and tabbed through in the order a
    // person decides: the sentence, its buttons, then the dismiss.
    return Semantics(
      container: true,
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            inList ? MitlistSpacing.sm : 0,
            0,
            inList ? MitlistSpacing.sm : 0,
            hasActions ? MitlistSpacing.md : 0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: lead,
                    height: rowHeight,
                    child: mark == null
                        ? null
                        : Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: SizedBox(
                              width: gutter == null
                                  ? null
                                  : MitlistSpacing.space11,
                              child: Center(child: mark),
                            ),
                          ),
                  ),
                  Expanded(
                    child: Semantics(
                      sortKey: const OrdinalSortKey(0),
                      child: Padding(
                        padding: EdgeInsets.only(
                          bottom: hasActions ? 0 : (rowHeight - lineHeight) / 2,
                        ),
                        child: words,
                      ),
                    ),
                  ),
                  if (dismiss != null)
                    Semantics(
                      sortKey: const OrdinalSortKey(2),
                      child: FocusTraversalOrder(
                        order: const NumericFocusOrder(2),
                        child: dismiss,
                      ),
                    )
                  else
                    const SizedBox(width: MitlistSpacing.sm),
                ],
              ),
              if (actions != null)
                Padding(
                  padding: EdgeInsetsDirectional.only(start: lead),
                  child: Semantics(
                    sortKey: const OrdinalSortKey(1),
                    child: FocusTraversalOrder(
                      order: const NumericFocusOrder(1),
                      child: actions,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One place for a quiet line: whatever [child] is (a line, or nothing) it
/// arrives with a fade and an unfold and leaves the same way, quicker than
/// it came, and is plainly there or gone under reduced motion. A new line
/// (another key) takes the old one's place in one motion.
class QuietLineSlot extends StatelessWidget {
  const QuietLineSlot({super.key, this.child});

  /// The line shown, keyed; null for none.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: MitlistAnimations.resolve(context, MitlistAnimations.medium),
      reverseDuration:
          MitlistAnimations.resolve(context, MitlistAnimations.fast),
      switchInCurve: MitlistAnimations.easeEnter,
      switchOutCurve: MitlistAnimations.easeExit,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SizeTransition(
          sizeFactor: animation,
          alignment: Alignment.topCenter,
          child: child,
        ),
      ),
      layoutBuilder: (current, previous) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [...previous, if (current != null) current],
      ),
      child: child ?? const SizedBox.shrink(key: ValueKey('quiet-line-none')),
    );
  }
}

/// A quiet line that arrives while the list is open (a housemate joined):
/// it unfolds and fades in once, the way [QuietLineSlot] brings a line in;
/// under reduced motion it is simply there.
class QuietLineEntrance extends StatefulWidget {
  const QuietLineEntrance({super.key, required this.child});

  final Widget child;

  @override
  State<QuietLineEntrance> createState() => _QuietLineEntranceState();
}

class _QuietLineEntranceState extends State<QuietLineEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: MitlistAnimations.medium);
  late final Animation<double> _curve =
      CurvedAnimation(parent: _controller, curve: MitlistAnimations.easeEnter);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.isAnimating || _controller.isCompleted) return;
    if (MitlistAnimations.enabled(context)) {
      _controller.forward();
    } else {
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _curve,
        child: SizeTransition(
          sizeFactor: _curve,
          alignment: Alignment.topCenter,
          child: widget.child,
        ),
      );
}
