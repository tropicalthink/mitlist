import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
/// shows up to [maxLines] faint lines, each saying why ("Due again · 6d
/// ago"); tapping one adds it, swiping one away hides it until it would be
/// due again. Folded, because these are guesses: the list the household
/// wrote comes first. A new household has no purchase history, so it sees
/// nothing here at all.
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

/// Swiped-away suggestions, per household: canonical id → when.
String _dismissedKey(String groupId) => 'restock_dismissed:$groupId';

class _RunningLowLinesState extends ConsumerState<RunningLowLines> {
  Map<String, DateTime> _dismissed = const {};
  bool _open = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadDismissed());
  }

  Future<void> _loadDismissed() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_dismissedKey(widget.groupId)) ?? [];
      final parsed = <String, DateTime>{};
      for (final entry in raw) {
        final split = entry.lastIndexOf('|');
        if (split <= 0) continue;
        final at = int.tryParse(entry.substring(split + 1));
        if (at == null) continue;
        parsed[entry.substring(0, split)] =
            DateTime.fromMillisecondsSinceEpoch(at);
      }
      if (mounted) setState(() => _dismissed = parsed);
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  Future<void> _dismiss(RestockSuggestion suggestion) async {
    final now = DateTime.now();
    setState(() {
      _dismissed = {..._dismissed, suggestion.canonicalItemId: now};
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_dismissedKey(widget.groupId), [
        for (final e in _dismissed.entries)
          '${e.key}|${e.value.millisecondsSinceEpoch}',
      ]);
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  /// Swiped away less than one buying cycle ago (at least a few days).
  bool _isDismissed(RestockSuggestion s) {
    final at = _dismissed[s.canonicalItemId];
    if (at == null) return false;
    final quiet = Duration(days: s.intervalDays < 3 ? 3 : s.intervalDays);
    return DateTime.now().difference(at) < quiet;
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
            !_isDismissed(s))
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
                    detail: _detail(l10n, s),
                    semanticLabel: '${s.name}. ${_detail(l10n, s)}',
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

  String _detail(AppLocalizations l10n, RestockSuggestion s) {
    final reason = switch (s.reason) {
      RestockReason.due => l10n.restockReasonDue,
      RestockReason.usual => l10n.restockReasonUsual,
      RestockReason.goesWith => l10n.restockReasonGoesWith,
    };
    return '$reason · ${l10n.runningLowDaysAgo(s.daysSince)}';
  }
}
