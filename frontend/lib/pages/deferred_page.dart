import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/animations.dart';
import '../utils/app_update.dart';
import '../utils/silent_failure.dart';
import '../widgets/load_error_state.dart';
import '../widgets/mitlist_app_bar.dart';
import 'app_part.dart';
import '../widgets/spinner.dart';

export 'app_part.dart';

/// A page whose code may still be on its way. Loaded already, it is the page
/// itself from the first frame. Otherwise the app's surface, a quiet spinner
/// once that takes a moment, and then the page; when it cannot be had, what
/// went wrong with a Retry. After a deploy the old files are gone for good,
/// so the app reloads itself at the same address, once.
class DeferredPage extends StatefulWidget {
  const DeferredPage({
    super.key,
    required this.part,
    required this.builder,
    this.reloadIfUpdated = reloadIfAppUpdated,
  });

  final AppPart part;
  final Widget Function() builder;

  /// Reloads the page when the server has a newer build than this one; false
  /// when there is nothing newer to load.
  final Future<bool> Function() reloadIfUpdated;

  @override
  State<DeferredPage> createState() => _DeferredPageState();
}

class _DeferredPageState extends State<DeferredPage> {
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (!widget.part.loaded) unawaited(_load());
  }

  Future<void> _load() async {
    try {
      await widget.part.load();
      if (mounted) setState(() {});
    } catch (e, st) {
      if (await widget.reloadIfUpdated()) return;
      reportSilentFailure(e, st);
      if (mounted) setState(() => _failed = true);
    }
  }

  void _retry() {
    setState(() => _failed = false);
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    if (widget.part.loaded) return widget.builder();
    return Scaffold(
      // A way back out while it loads or when it did not.
      appBar: Navigator.of(context).canPop()
          ? const MitlistAppBar(
              title: SizedBox.shrink(),
              showStandardActions: false,
            )
          : null,
      body: _failed
          ? LoadErrorState(
              title: AppLocalizations.of(context)!.commonSomethingWentWrong,
              onRetry: _retry,
            )
          : const _QuietSpinner(),
    );
  }
}

/// Nothing at first, so a page that is there in a moment does not blink a
/// spinner.
class _QuietSpinner extends StatelessWidget {
  const _QuietSpinner();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: MitlistAnimations.partReveal,
        curve: const Interval(0.6, 1),
        builder: (context, t, child) => Opacity(opacity: t, child: child),
        child: const SizedBox(
          width: 28,
          height: 28,
          child: AppSpinner(),
        ),
      ),
    );
  }
}
