import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/spacing.dart';
import 'app_button.dart';
import 'app_button_pair.dart';
import 'app_icon.dart';
import 'empty_state.dart';

/// The one design for "this could not load": what failed, what to do about
/// it, and Retry. Screens wrap it to stay pull-to-refresh scrollable.
class LoadErrorState extends StatelessWidget {
  const LoadErrorState({
    super.key,
    this.title,
    this.message,
    this.paddingPreset = AppEmptyStatePadding.lg,
    required this.onRetry,
  });

  /// What failed, e.g. "Couldn't load chores"; left out where the page's own
  /// title says it.
  final String? title;

  /// A friendly reason; defaults to "Check your connection and try again."
  final String? message;
  final AppEmptyStatePadding paddingPreset;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final state = AppEmptyState(
      paddingPreset: paddingPreset,
      title: title ?? l10n.loadErrorPage,
      description: message ?? l10n.commonCheckConnection,
      action: AppButton(
        variant: AppButtonVariant.outline,
        color: AppButtonColor.neutral,
        text: l10n.commonRetry,
        icon: const AppIcon(name: 'arrowPath'),
        onPressed: onRetry,
      ),
    );
    // In the middle of the page, also where the page scrolls and so gives no
    // height; a part of a page or a sheet takes only its own room.
    return ScreenErrorShown(
      child: paddingPreset == AppEmptyStatePadding.lg
          ? ConstrainedBox(
              constraints: BoxConstraints(
                  minHeight: MediaQuery.sizeOf(context).height * 0.75),
              child: Center(child: state),
            )
          : Center(heightFactor: 1, child: state),
    );
  }
}

/// While one is on screen the sync bar's "Couldn't refresh" stays away, so a
/// page that did not load is told once, where the Retry is.
class ScreenErrorShown extends StatefulWidget {
  const ScreenErrorShown({super.key, required this.child});

  final Widget child;

  /// How many are on screen; the other tabs keep theirs, unseen.
  static final ValueNotifier<int> shown = ValueNotifier<int>(0);

  @override
  State<ScreenErrorShown> createState() => _ScreenErrorShownState();
}

class _ScreenErrorShownState extends State<ScreenErrorShown> {
  bool _counted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _count(TickerMode.valuesOf(context).enabled);
  }

  @override
  void dispose() {
    _count(false);
    super.dispose();
  }

  void _count(bool on) {
    if (on == _counted) return;
    _counted = on;
    // Not during build: the bar listening to this would rebuild mid-frame.
    scheduleMicrotask(() => ScreenErrorShown.shown.value += on ? 1 : -1);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The end of a list whose next page did not come: one line and Retry.
class LoadMoreError extends StatelessWidget {
  const LoadMoreError({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.md),
      child: WordsWithButton(
        words: Text(
          l10n.activityFeedLoadMoreError,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        button: AppButton(
          text: l10n.commonRetry,
          variant: AppButtonVariant.outline,
          color: AppButtonColor.neutral,
          size: AppButtonSize.sm,
          onPressed: onRetry,
        ),
      ),
    );
  }
}
