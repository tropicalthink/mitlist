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
import '../theme/spacing.dart';
import '../theme/typography.dart';
import '../utils/outbox_op_label.dart';
import 'app_card.dart';
import 'app_bottom_sheet.dart';

/// A small banner that shows offline, syncing, or sync-error states.
class OfflineBanner extends ConsumerWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stateAsync = ref.watch(outboxStateProvider);
    final initialSync = ref.watch(initialSyncProvider);

    return stateAsync.when(
      data: (state) {
        if (state.status == OutboxStatus.online) {
          // Outbox is quiet — give the bar to the cold-start refresh, so a
          // launch on stale cache is visibly syncing (or visibly failed).
          return switch (initialSync) {
            InitialSyncStatus.syncing =>
              const _InitialSyncBanner(failed: false),
            // A screen that already shows its own load error (and Retry)
            // says it once; a red bar above it would say it twice.
            InitialSyncStatus.failed => ValueListenableBuilder<int>(
                valueListenable: ScreenErrorShown._shown,
                builder: (context, shown, _) => shown > 0
                    ? const SizedBox.shrink()
                    : const _InitialSyncBanner(failed: true),
              ),
            _ => const SizedBox.shrink(),
          };
        }
        return _Banner(state: state);
      },
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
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
      OutboxStatus.syncing => (
          colorScheme.primary,
          colorScheme.onPrimary,
          Icons.sync,
          state.pendingCount > 1
              ? l10n.offlineBannerSyncingCount(state.pendingCount)
              : l10n.offlineBannerSyncing,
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
          colorScheme.tertiary,
          colorScheme.onTertiary,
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
    final stored = op.lastError?.trim();
    final error =
        stored == null || stored.isEmpty ? null : outboxErrorText(l10n, stored);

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

/// The cold-start refresh bar. Quiet on purpose: every screen already shows
/// its saved copy, so a refresh still out, or one that did not land, is a
/// normal moment on a weak signal, not an alarm. Nothing shows for the
/// first [_quietFor] of a refresh; after that a neutral "Refreshing…". A
/// failed one says how old the saved copy is and retries on a tap.
class _InitialSyncBanner extends ConsumerStatefulWidget {
  const _InitialSyncBanner({required this.failed});

  final bool failed;

  @override
  ConsumerState<_InitialSyncBanner> createState() => _InitialSyncBannerState();
}

class _InitialSyncBannerState extends ConsumerState<_InitialSyncBanner> {
  static const _quietFor = Duration(seconds: 5);

  Timer? _quiet;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    if (!widget.failed) {
      _quiet = Timer(_quietFor, () {
        if (mounted) setState(() => _slow = true);
      });
    }
  }

  @override
  void dispose() {
    _quiet?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final failed = widget.failed;
    if (!failed && !_slow) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final topInset = MediaQuery.paddingOf(context).top;
    final savedState = ref.watch(lastServerContactProvider);
    // Not before the saved copy's age is known: one wording, no flicker.
    if (failed && !savedState.hasValue && !savedState.hasError) {
      return const SizedBox.shrink();
    }
    final saved = savedState.valueOrNull;
    final message = !failed
        ? l10n.initialSyncRefreshing
        : saved == null
            ? l10n.initialSyncFailed
            : l10n.initialSyncSavedCopy(featureBoardRelativeTime(l10n, saved));
    final ink = colorScheme.onSurfaceVariant;

    return Material(
      color: colorScheme.surfaceContainerHighest,
      child: InkWell(
        onTap: failed
            ? () => ref.read(initialSyncProvider.notifier).retry()
            : null,
        child: Semantics(
          button: failed,
          hint: failed ? l10n.offlineBannerRetry : null,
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
                  Icon(failed ? Icons.history : Icons.sync,
                      size: 16, color: ink),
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
                  if (failed) Icon(Icons.refresh, size: 14, color: ink),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
