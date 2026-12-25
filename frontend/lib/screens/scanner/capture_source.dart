import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/brand/squirrel_act.dart';
import '../../widgets/brand/squirrel_motion.dart';
import '../../widgets/spinner.dart';
import 'smart_capture_flow.dart'
    if (dart.library.js_interop) 'smart_capture_deferred.dart';

/// Asks whether to take a photo or pick one from the gallery.
Future<ImageSource?> pickCaptureSource(
  BuildContext context, {
  required String title,
}) {
  final l10n = AppLocalizations.of(context)!;
  prepareSmartCapture();
  return showAppBottomSheet<ImageSource>(
    context: context,
    title: title,
    body: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const AppIcon(name: 'camera'),
          title: Text(l10n.scanTakePhoto),
          onTap: () => Navigator.of(context).pop(ImageSource.camera),
        ),
        ListTile(
          leading: const AppIcon(name: 'image'),
          title: Text(l10n.scanChooseFromGallery),
          onTap: () => Navigator.of(context).pop(ImageSource.gallery),
        ),
      ],
    ),
  );
}

/// A blocking "reading…" panel over the whole app while a photo is read on
/// the device. A read that takes a while (a long receipt, a browser's first
/// scan, which fetches the reader) is the app's one long wait with nothing
/// else to look at: from [kLongWait] on the squirrel sits over the spinner
/// and nibbles its acorn. Close it with the returned function, which removes this panel
/// and nothing else: a page pushed over it meanwhile stays, and when a page
/// swap already took it away with the page below, closing does nothing.
VoidCallback showScanProgress(BuildContext context, String message) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<void>(
    context: context,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    barrierColor: Theme.of(context).dialogTheme.barrierColor ?? Colors.black54,
    barrierDismissible: false,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    builder: (dialogContext) => PopScope(
      canPop: false,
      child: Center(child: _ScanProgressPanel(message: message)),
    ),
  );
  unawaited(navigator.push(route));
  return () {
    if (navigator.mounted && route.isActive) navigator.removeRoute(route);
  };
}

/// How long a read may take before the squirrel comes to wait along.
const kLongWait = Duration(milliseconds: 1500);

/// The spinner and what is being read; after [kLongWait], the squirrel over
/// them. The panel grows for it from its middle, so the words stay put.
class _ScanProgressPanel extends StatefulWidget {
  const _ScanProgressPanel({required this.message});

  final String message;

  @override
  State<_ScanProgressPanel> createState() => _ScanProgressPanelState();
}

class _ScanProgressPanelState extends State<_ScanProgressPanel> {
  static const _squirrel = 96.0;

  late final Timer _wait;
  bool _long = false;

  @override
  void initState() {
    super.initState();
    _wait = Timer(kLongWait, () => setState(() => _long = true));
  }

  @override
  void dispose() {
    _wait.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final grow = MitlistAnimations.resolve(
        context, SpringCurve.settleTime(MitlistSprings.settle));
    final still = grow == Duration.zero;
    final Widget squirrel = !_long
        ? const SizedBox(width: _squirrel)
        : Padding(
            padding: const EdgeInsets.only(
              top: MitlistSpacing.sm,
              bottom: MitlistSpacing.md,
            ),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: still ? 1 : 0, end: 1),
              duration: grow,
              builder: (context, t, child) => Opacity(opacity: t, child: child),
              child: const SquirrelMotion(
                act: SquirrelAct.nibble,
                size: _squirrel,
              ),
            ),
          );
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: MitlistSpacing.lg,
        vertical: MitlistSpacing.md,
      ),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // With reduced motion it is simply there.
          if (still)
            squirrel
          else
            AnimatedSize(
              duration: grow,
              curve: const SpringCurve(MitlistSprings.settle),
              child: squirrel,
            ),
          const AppSpinner(size: AppSpinnerSize.lg),
          const SizedBox(height: MitlistSpacing.md),
          Text(widget.message, style: textTheme.bodyMedium),
        ],
      ),
    );
  }
}
