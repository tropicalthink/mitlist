import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../providers/initial_sync_provider.dart';
import '../providers/last_sync_provider.dart';
import '../providers/outbox_provider.dart';
import '../router.dart';
import '../sheets/conflict_resolution_sheet.dart';
import '../screens/you/feature_board_widgets.dart'
    show featureBoardRelativeTime;
import '../sheets/failed_changes_sheet.dart';
import '../storage/app_database.dart';
import '../theme/animations.dart';
import '../theme/spacing.dart';
import '../theme/typography.dart';
import '../utils/outbox_op_label.dart';
import 'app_card.dart';
import 'app_bottom_sheet.dart';

/// How long a problem must last before the bar says so. A network handover
/// that drops the connection for half a second, or a change refused and
/// retried at once, never moves the screen.
const kSyncBarSettle = Duration(seconds: 1);

/// What the bar is saying, if anything.
enum _BarKind { outbox, refreshFailed }

/// The sync bar above every screen. It speaks only when something went
/// wrong: offline, a change the server refused, a conflict, or the launch
/// refresh that did not land. Changes going out, however slowly, and a
/// refresh still running show nothing.
///
/// A problem shows once it has lasted [kSyncBarSettle]. The bar then grows
/// in from nothing and the screen eases down with it, and leaves quicker
/// than it came; reduced motion makes both instant. Given a [child] (the
/// routed pages, see `AppFrame`), the bar takes the status-bar strip from
/// it as it grows, so the content moves down by the bar's own height and no
/// more, smoothly, never in a jump.
class OfflineBanner extends ConsumerStatefulWidget {
  const OfflineBanner({super.key, this.child});

  /// The screen under the bar.
  final Widget? child;

  @override
  ConsumerState<OfflineBanner> createState() => _OfflineBannerState();
}

class _OfflineBannerState extends ConsumerState<OfflineBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: MitlistAnimations.banner,
    reverseDuration: MitlistAnimations.fast,
  )..addStatusListener(_onMotionStatus);
  late final Animation<double> _height = CurvedAnimation(
    parent: _motion,
    curve: MitlistAnimations.easeEnter,
    reverseCurve: MitlistAnimations.easeExit,
  );

  /// What the bar shows now (also while it leaves); null when it is gone.
  _BarKind? _shown;
  OutboxState? _shownState;

  /// What the states ask for, waiting out [kSyncBarSettle].
  _BarKind? _wanted;
  Timer? _settle;

  @override
  void initState() {
    super.initState();
    ScreenErrorShown._shown.addListener(_onScreenError);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion
      ..duration = MitlistAnimations.resolve(context, MitlistAnimations.banner)
      ..reverseDuration =
          MitlistAnimations.resolve(context, MitlistAnimations.fast);
  }

  @override
  void dispose() {
    ScreenErrorShown._shown.removeListener(_onScreenError);
    _settle?.cancel();
    _motion.dispose();
    super.dispose();
  }

  void _onScreenError() {
    if (mounted) setState(() {});
  }

  void _onMotionStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && mounted) {
      setState(() {
        _shown = null;
        _shownState = null;
      });
    }
  }

  /// The bar these states call for, or null when all is well.
  _BarKind? _kindFor(OutboxState? state, InitialSyncStatus initial) {
    if (state != null && state.status != OutboxStatus.online) {
      return _BarKind.outbox;
    }
    // A screen that already shows its own load error (and Retry) says it
    // once; a bar above it would say it twice.
    if (initial == InitialSyncStatus.failed &&
        ScreenErrorShown._shown.value == 0) {
      return _BarKind.refreshFailed;
    }
    return null;
  }

  /// Follows what the states ask for: a problem waits out the settle time
  /// before the bar comes in, all well again sends it away at once.
  void _follow(_BarKind? want, OutboxState? state) {
    if (want == _BarKind.outbox && _shown == _BarKind.outbox) {
      _shownState = state;
    }
    if (want == _wanted) return;
    _wanted = want;
    _settle?.cancel();
    _settle = null;
    if (want == null) {
      // Not during build: with reduced motion the bar is gone at once,
      // which rebuilds this.
      if (_shown != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _wanted == null) _motion.reverse();
        });
      }
      return;
    }
    if (_shown != null && _motion.status != AnimationStatus.reverse) {
      // Already showing one problem: it becomes the other in place.
      _shown = want;
      _shownState = state;
      return;
    }
    _settle = Timer(kSyncBarSettle, () {
      if (!mounted || _wanted != want) return;
      setState(() {
        _shown = want;
        _shownState = ref.read(outboxStateProvider).valueOrNull;
      });
      _motion.forward();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(outboxStateProvider).valueOrNull;
    final initial = ref.watch(initialSyncProvider);
    _follow(_kindFor(state, initial), state);

    final bar = switch (_shown) {
      _BarKind.outbox when _shownState != null => _Banner(state: _shownState!),
      _BarKind.refreshFailed => const _RefreshFailedBar(),
      _ => null,
    };
    final child = widget.child;
    return AnimatedBuilder(
      animation: _height,
      builder: (context, _) {
        final t = bar == null ? 0.0 : _height.value.clamp(0.0, 1.0);
        final slot = bar == null || t == 0
            ? const SizedBox.shrink()
            : ClipRect(
                child: Align(
                  // Slides down from behind the status bar.
                  alignment: Alignment.bottomCenter,
                  heightFactor: t,
                  child: bar,
                ),
              );
        if (child == null) return slot;
        // The bar covers the status-bar strip (its own top padding), so the
        // screen gives that strip up as the bar grows: the content moves by
        // the bar's height alone, frame by frame.
        final media = MediaQuery.of(context);
        final top = media.padding.top * (1 - t);
        return Column(
          children: [
            slot,
            Expanded(
              child: MediaQuery(
                data: media.copyWith(
                  padding: media.padding.copyWith(top: top),
                  viewPadding: media.viewPadding.copyWith(
                    top: media.viewPadding.top * (1 - t),
                  ),
                ),
                child: child,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Wrap a screen's full load-error state (message and Retry) in this. While
/// one is on screen the bar's "Couldn't refresh" stays away, so the error
/// is said once, where the Retry is.
class ScreenErrorShown extends StatefulWidget {
  const ScreenErrorShown({super.key, required this.child});

  final Widget child;

  static final ValueNotifier<int> _shown = ValueNotifier<int>(0);

  @override
  State<ScreenErrorShown> createState() => _ScreenErrorShownState();
}

class _ScreenErrorShownState extends State<ScreenErrorShown> {
  @override
  void initState() {
    super.initState();
    // Not during build: the bar listening to this would rebuild mid-frame.
    scheduleMicrotask(() => ScreenErrorShown._shown.value++);
  }

  @override
  void dispose() {
    scheduleMicrotask(() => ScreenErrorShown._shown.value--);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _Banner extends ConsumerWidget {
  final OutboxState state;

  const _Banner({required this.state});

  /// Whether a sheet opened from the banner is still up. The banner sits
  /// above the Navigator, so a modal barrier never covers it and every extra
  /// tap while a sheet is open would stack another one on top. One banner
  /// exists per app, so a class-level flag is enough to serialise them.
  static bool _sheetOpen = false;

  /// Runs [open] unless a banner sheet is already showing, and clears the
  /// guard once that sheet has been dismissed.
  static Future<void> _openOnce(Future<void> Function() open) async {
    if (_sheetOpen) return;
    _sheetOpen = true;
    try {
      await open();
    } finally {
      _sheetOpen = false;
    }
  }

  /// Tapping the banner is an explicit "check again" gesture, so honour it with
  /// a fresh probe instead of letting the cached verdict stand until its TTL
  /// expires. Fire-and-forget: the banner repaints when the re-run state lands.
  void _recheck(WidgetRef ref) {
    unawaited(
      ref
          .read(connectivityServiceProvider)
          .isOnline(forceProbe: true)
          .then((_) => ref.invalidate(outboxStateProvider)),
    );
  }

  Future<void> _showDetails(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    return showAppBottomSheet<void>(
      context: context,
      title: l10n.offlineBannerTitle,
      body: Padding(
        padding: const EdgeInsets.all(MitlistSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _detailRow(context, Icons.cloud_off,
                l10n.offlineBannerStatusOffline, state.isOffline, colorScheme),
            _detailRow(context, Icons.sync, l10n.offlineBannerStatusPending,
                state.pendingCount, colorScheme),
            _detailRow(context, Icons.sync_problem,
                l10n.offlineBannerStatusFailed, state.failedCount, colorScheme),
            const _LastUpdatedLine(),
            const SizedBox(height: MitlistSpacing.md),
            const _PendingOpsSection(),
            const SizedBox(height: MitlistSpacing.md),
            if (state.hasErrors)
              AppCard(
                variant: AppCardVariant.soft,
                tint: AppCardTint.warning,
                padding: AppCardPadding.md,
                child: Text(
                  l10n.offlineBannerRetryHint,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            if (state.isOffline)
              AppCard(
                variant: AppCardVariant.soft,
                tint: AppCardTint.warning,
                padding: AppCardPadding.md,
                child: Text(
                  l10n.offlineBannerOfflineHint,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _detailRow(BuildContext context, IconData icon, String label,
      dynamic value, ColorScheme colorScheme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
      child: Row(
        children: [
          Icon(icon, size: 18, color: colorScheme.onSurfaceVariant),
          const SizedBox(width: MitlistSpacing.sm),
          Expanded(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium)),
          if (value is bool)
            Icon(
              value ? Icons.check_circle : Icons.cancel,
              size: 18,
              color: value ? colorScheme.tertiary : colorScheme.error,
            )
          else
            Text(
              '$value',
              style: MitlistTypography.figure(
                  color: Theme.of(context).colorScheme.onSurface),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    // Each bar colour with the label colour the theme pairs with it, so the
    // words read in light and dark and in every accent.
    final (color, onColor, icon, message) = switch (state.status) {
      OutboxStatus.offline => (
          colorScheme.secondary,
          colorScheme.onSecondary,
          Icons.cloud_off,
          l10n.offlineBannerBarOffline,
        ),
      OutboxStatus.error => (
          colorScheme.error,
          colorScheme.onError,
          Icons.sync_problem,
          state.failedCount > 1
              ? l10n.offlineBannerFailedCount(state.failedCount)
              : l10n.offlineBannerFailedOne,
        ),
      OutboxStatus.conflict => (
          colorScheme.secondary,
          colorScheme.onSecondary,
          Icons.merge_type,
          state.conflictCount > 1
              ? l10n.offlineBannerConflictCount(state.conflictCount)
              : l10n.offlineBannerConflictOne,
        ),
      OutboxStatus.online => (
          colorScheme.onSurfaceVariant,
          colorScheme.surface,
          Icons.check,
          '',
        ),
    };

    final topInset = MediaQuery.paddingOf(context).top;

    return Material(
      color: color,
      // A node of its own: merged upwards, the bar's tap area for a screen
      // reader was the whole screen, and its middle opened the page below.
      child: Semantics(
        container: true,
        button: true,
        child: InkWell(
          onTap: () {
            // The banner lives in MaterialApp.builder, above the Navigator, so
            // its own context cannot open routes — showModalBottomSheet would
            // throw "no Navigator found" and the tap would silently do nothing.
            // Borrow a context from inside the root navigator instead.
            final sheetContext = rootNavigatorKey.currentContext;
            if (sheetContext == null) return;
            if (state.hasConflicts) {
              unawaited(
                  _openOnce(() => showConflictResolutionSheet(sheetContext)));
            } else if (state.hasErrors) {
              unawaited(_openOnce(() => showFailedChangesSheet(sheetContext)));
            } else {
              if (state.isOffline) _recheck(ref);
              unawaited(_openOnce(() => _showDetails(sheetContext)));
            }
          },
          child: Padding(
            padding: EdgeInsets.only(top: topInset),
            child: Container(
              width: double.infinity,
              // With Retry the bar is its 44 dp height, so it adds no padding.
              constraints: state.hasErrors
                  ? const BoxConstraints(minHeight: MitlistSpacing.space11)
                  : null,
              padding: EdgeInsets.symmetric(
                horizontal: MitlistSpacing.md,
                vertical: state.hasErrors ? 0 : MitlistSpacing.sm,
              ),
              child: Row(
                children: [
                  Icon(icon, size: 16, color: onColor),
                  const SizedBox(width: MitlistSpacing.sm),
                  Expanded(
                    child: Text(
                      message,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: onColor,
                          ),
                    ),
                  ),
                  if (state.hasErrors) ...[
                    Semantics(
                      container: true,
                      button: true,
                      child: InkWell(
                        onTap: () => _retry(ref),
                        child: Container(
                          constraints: const BoxConstraints(
                            minHeight: MitlistSpacing.space11,
                            minWidth: MitlistSpacing.space11,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: MitlistSpacing.xs,
                          ),
                          alignment: Alignment.center,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                l10n.offlineBannerRetry,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      color: onColor,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                              const SizedBox(width: MitlistSpacing.xs),
                              Icon(Icons.refresh, size: 14, color: onColor),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: MitlistSpacing.xs),
                  Icon(Icons.chevron_right, size: 14, color: onColor),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _retry(WidgetRef ref) {
    final coordinator = ref.read(outboxCoordinatorProvider).valueOrNull;
    coordinator?.retryFailed();
  }
}

/// The "what is syncing" list in the sync-status sheet: every still-queued
/// outbox op, oldest first, labelled by what it does ("Check off — Milk").
class _PendingOpsSection extends ConsumerWidget {
  const _PendingOpsSection();

  /// Rows rendered before collapsing the rest into an "and N more" footer.
  static const _maxRows = 50;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final ops =
        ref.watch(pendingOutboxOpsProvider).valueOrNull ?? const <OutboxOp>[];
    final shown = ops.take(_maxRows).toList(growable: false);
    final hidden = ops.length - shown.length;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
          child: Text(
            l10n.offlineBannerQueueHeading,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall,
          ),
        ),
        if (ops.isEmpty)
          Text(
            l10n.offlineBannerQueueEmpty,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          )
        else
          AppCard(
            variant: AppCardVariant.outlined,
            padding: AppCardPadding.none,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < shown.length; i++) ...[
                  if (i > 0)
                    Divider(height: 1, color: theme.colorScheme.outlineVariant),
                  _PendingOpRow(op: shown[i]),
                ],
              ],
            ),
          ),
        if (hidden > 0)
          Padding(
            padding: const EdgeInsets.only(top: MitlistSpacing.sm),
            child: Text(
              l10n.offlineBannerQueueMore(hidden),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

class _PendingOpRow extends ConsumerWidget {
  const _PendingOpRow({required this.op});

  final OutboxOp op;

  static IconData _icon(OutboxOpDomain domain) => switch (domain) {
        OutboxOpDomain.list => Icons.checklist,
        OutboxOpDomain.money => Icons.payments_outlined,
        OutboxOpDomain.chores => Icons.cleaning_services_outlined,
        OutboxOpDomain.recipes => Icons.restaurant_menu,
        OutboxOpDomain.pinboard => Icons.push_pin_outlined,
        OutboxOpDomain.telemetry => Icons.insights_outlined,
        OutboxOpDomain.other => Icons.sync,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    final itemId = outboxOpItemIdForNameLookup(op);
    final itemName = itemId == null
        ? null
        : ref.watch(outboxListItemNameProvider(itemId)).valueOrNull;
    final label = outboxOpLabel(l10n, op, itemName: itemName);

    final meta = [
      featureBoardRelativeTime(l10n, op.createdAt),
      if (op.attemptCount > 0) l10n.offlineBannerQueueAttempt(op.attemptCount),
    ].join(' · ');
    final error = outboxOpErrorText(l10n, op);

    return Semantics(
      container: true,
      label: '$label, $meta',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: MitlistSpacing.space11),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: MitlistSpacing.space3,
            vertical: MitlistSpacing.sm,
          ),
          child: Row(
            children: [
              Icon(_icon(outboxOpDomain(op)), size: 20, color: muted),
              const SizedBox(width: MitlistSpacing.space3),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                    if (op.attemptCount > 0 && error != null)
                      Text(
                        error,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.error),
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

/// When the app last heard from the server, in the sync-status sheet. Says
/// nothing before the first time.
class _LastUpdatedLine extends ConsumerWidget {
  const _LastUpdatedLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final when = ref.watch(lastServerContactProvider).valueOrNull;
    if (when == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: MitlistSpacing.sm),
      child: Text(
        l10n.syncLastUpdated(featureBoardRelativeTime(l10n, when)),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    );
  }
}

/// The launch refresh that did not land. Quiet on purpose: every screen
/// already shows its saved copy, so this is a normal moment on a weak
/// signal, not an alarm. It says how old the saved copy is and retries on a
/// tap. A refresh still running says nothing.
class _RefreshFailedBar extends ConsumerWidget {
  const _RefreshFailedBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final topInset = MediaQuery.paddingOf(context).top;
    final savedState = ref.watch(lastServerContactProvider);
    // Not before the saved copy's age is known: one wording, no flicker.
    if (!savedState.hasValue && !savedState.hasError) {
      return const SizedBox.shrink();
    }
    final saved = savedState.valueOrNull;
    final message = saved == null
        ? l10n.initialSyncFailed
        : l10n.initialSyncSavedCopy(featureBoardRelativeTime(l10n, saved));
    final ink = colorScheme.onSurfaceVariant;

    return Material(
      color: colorScheme.surfaceContainerHighest,
      child: InkWell(
        onTap: () => ref.read(initialSyncProvider.notifier).retry(),
        child: Semantics(
          button: true,
          hint: l10n.offlineBannerRetry,
          child: Padding(
            padding: EdgeInsets.only(top: topInset),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: MitlistSpacing.md,
                vertical: MitlistSpacing.sm,
              ),
              child: Row(
                children: [
                  Icon(Icons.history, size: 16, color: ink),
                  const SizedBox(width: MitlistSpacing.sm),
                  Expanded(
                    child: Text(
                      message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .labelSmall
                          ?.copyWith(color: ink),
                    ),
                  ),
                  Icon(Icons.refresh, size: 14, color: ink),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
