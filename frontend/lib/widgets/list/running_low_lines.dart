import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/grocery_provider.dart';
import '../../services/restock_service.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../app_icon.dart';
import '../app_tap.dart';
import '../item_icon.dart';
import '../motion_size.dart';
import 'list_suggestion_line.dart';
import '../../utils/silent_failure.dart';

/// What the household will probably need soon, folded at the end of a
/// shopping list into one quiet row ("3 things running low"). Opening it
/// shows up to [maxLines] faint lines, each saying why ("Every week or so,
/// last bought 9 days ago"); tapping one adds it, swiping one away hides it
/// for the household until it would be due again. Folded, because these are
/// guesses: the list the household wrote comes first. A new household has no
/// purchase history, so it sees nothing here at all.
///
/// Renders nothing while loading, on error, or when nothing is left after
/// dropping what the list already has and what was swiped away: no spinners
/// or error UI, so it never clutters the list.
class RunningLowLines extends ConsumerStatefulWidget {
  const RunningLowLines({
    super.key,
    required this.groupId,
    required this.currentItemNames,
    this.currentCanonicalIds = const {},
    required this.onAdd,
    this.maxLines = 3,
  });

  /// The household group whose purchase history the predictor reads.
  final String groupId;

  /// Lowercased names of items already on the open list.
  final Set<String> currentItemNames;

  /// Canonical items already on the open list. A row typed as "Milch" and a
  /// suggestion named "Whole milk" share an item even though the names differ.
  final Set<String> currentCanonicalIds;

  /// The screen writes the item through the offline-first path.
  final void Function(RestockSuggestion suggestion) onAdd;
  final int maxLines;

  @override
  ConsumerState<RunningLowLines> createState() => _RunningLowLinesState();
}

class _RunningLowLinesState extends ConsumerState<RunningLowLines> {
  /// Swiped away here: gone on the frame of the swipe, before the household
  /// has been told.
  final Set<String> _waved = {};
  bool _open = false;

  Future<void> _dismiss(RestockSuggestion suggestion) async {
    setState(() => _waved.add(suggestion.canonicalItemId));
    try {
      await ref.read(learningServiceProvider).notNow(
            groupId: widget.groupId,
            userId: '',
            canonicalItemId: suggestion.canonicalItemId,
          );
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  @override
  Widget build(BuildContext context) {
    final asyncValue = ref.watch(runningLowProvider(widget.groupId));
    final suggestions = asyncValue.valueOrNull;
    if (suggestions == null) return const SizedBox.shrink();
    final shown = suggestions
        .where((s) =>
            !widget.currentItemNames.contains(s.name.toLowerCase()) &&
            !widget.currentCanonicalIds.contains(s.canonicalItemId) &&
            !_waved.contains(s.canonicalItemId))
        .take(widget.maxLines)
        .toList();
    if (shown.isEmpty) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final motion = MediaQuery.of(context).disableAnimations
        ? Duration.zero
        : MitlistAnimations.fast;
    return Padding(
      padding: const EdgeInsets.only(top: MitlistSpacing.md),
      child: MotionSize(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppTap(
              key: const ValueKey('running-low-toggle'),
              ink: true,
              expanded: _open,
              onTap: () => setState(() => _open = !_open),
              child: Container(
                constraints:
                    const BoxConstraints(minHeight: MitlistSpacing.space11),
                padding:
                    const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.runningLowCount(shown.length),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            theme.textTheme.labelMedium?.copyWith(color: muted),
                      ),
                    ),
                    AnimatedRotation(
                      turns: _open ? 0.5 : 0,
                      duration: motion,
                      curve: const SpringCurve(MitlistSprings.snap),
                      child:
                          AppIcon(name: 'chevronDown', size: 16, color: muted),
                    ),
                  ],
                ),
              ),
            ),
            if (_open)
              for (final s in shown)
                Dismissible(
                  key: ValueKey('restock-${s.canonicalItemId}'),
                  onDismissed: (_) => unawaited(_dismiss(s)),
                  child: ListSuggestionLine(
                    name: s.name,
                    picture: ItemIcon(
                      canonicalItemId: s.canonicalItemId,
                      name: s.name,
                    ),
                    reason: restockReasonText(l10n, s),
                    semanticLabel: '${s.name}. ${restockReasonText(l10n, s)}',
                    onTap: () => widget.onAdd(s),
                    onRemove: () => unawaited(_dismiss(s)),
                    removeLabel: l10n.commonDismiss,
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// Why [s] is offered, as a person would say it: "Every 8 days or so, last
/// bought 9 days ago".
String restockReasonText(AppLocalizations l10n, RestockSuggestion s) {
  switch (s.reason) {
    case RestockReason.goesWith:
      return l10n.restockReasonGoesWith;
    case RestockReason.lastYear:
      return l10n.restockReasonLastYear;
    case RestockReason.due || RestockReason.usual:
      final days = s.intervalDays;
      final rhythm = days < 21 && days % 7 != 0
          ? l10n.restockEveryDays(days)
          : days < 60
              ? l10n.restockEveryWeeks((days / 7).round())
              : l10n.restockEveryMonths((days / 30).round());
      return l10n.restockReasonRhythm(rhythm, s.daysSince);
  }
}
