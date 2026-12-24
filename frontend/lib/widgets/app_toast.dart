import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../moments/moment_director.dart';
import '../theme/animations.dart';
import '../theme/colors.dart';
import '../theme/shadows.dart';
import '../theme/spacing.dart';
import '../utils/haptics.dart';
import 'app_icon.dart';
import 'app_tap.dart';

/// What a toast is telling the user. This is the part Material's SnackBar
/// never had: today a settlement recorded and a settlement that failed produce
/// the same grey pill, so the only way to tell them apart is to read.
enum AppToastTone {
  /// Something the user asked for happened.
  success,

  /// Something the user asked for did not happen.
  error,

  /// Neither — a state change worth mentioning.
  info,
}

/// The app's confirmation layer.
///
/// One place decides what a confirmation looks like, how long it stays, and
/// what it feels like, so the answer is the same on every screen. Toasts are
/// drawn in the same material as everything else — 2px ink border, zero
/// radius, hard ink offset — rather than Material's floating grey pill, and
/// each one carries a bordered swatch that says at a glance whether the thing
/// worked.
///
/// Every toast also fires the haptic for its tone. That is the real reason
/// this is centralised: the app has had a four-tier haptic vocabulary in
/// `utils/haptics.dart` all along and almost nothing called it. Routing
/// confirmations through here gives every one of them the right feel without
/// touching the call site.
class AppToast {
  const AppToast._();

  /// [haptic] false when the moment the toast closes already played its
  /// own (plan 072): one haptic per moment.
  static void success(
    BuildContext context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
    bool haptic = true,
  }) =>
      _show(context, message, AppToastTone.success,
          actionLabel: actionLabel, onAction: onAction, haptic: haptic);

  static void error(
    BuildContext context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) =>
      _show(context, message, AppToastTone.error,
          actionLabel: actionLabel, onAction: onAction);

  static void info(
    BuildContext context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
  }) =>
      _show(context, message, AppToastTone.info,
          duration: duration, actionLabel: actionLabel, onAction: onAction);

  /// A success the user can take back. Stays ten seconds, over three times as
  /// long as a plain confirmation, because an undo nobody has time to reach is
  /// a decoration.
  ///
  /// [haptic] false when the moment the toast follows already played its
  /// own (a tick's pen lifting, plan 072): one haptic per moment.
  static void undo(
    BuildContext context, {
    required String message,
    required VoidCallback onUndo,
    bool haptic = true,
  }) {
    final l10n = AppLocalizations.of(context)!;
    _show(
      context,
      message,
      AppToastTone.success,
      duration: undoDuration,
      actionLabel: l10n.commonUndo,
      onAction: onUndo,
      haptic: haptic,
      undo: true,
    );
  }

  /// An inbound push notification, shown while the app is in the foreground.
  ///
  /// Takes a messenger rather than a context because it fires from a stream
  /// listener with no element of its own. Tone is [AppToastTone.info]: nothing
  /// the user just did succeeded or failed, something arrived.
  static void notification(
    ScaffoldMessengerState messenger, {
    String? title,
    required String body,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    messenger
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          padding: EdgeInsets.zero,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.all(MitlistSpacing.space4),
          duration: _long(messenger.context, onAction)
              ? screenReaderActionDuration
              : notificationDuration,
          content: _ToastBody(
            message: body,
            title: title,
            tone: AppToastTone.info,
            actionLabel: actionLabel,
            onAction: onAction,
          ),
        ),
      );
  }

  static const Duration successDuration = Duration(seconds: 3);
  static const Duration notificationDuration = Duration(seconds: 5);
  static const Duration infoDuration = Duration(seconds: 4);

  /// Errors linger: the user has to read them, and often act on them.
  static const Duration errorDuration = Duration(seconds: 5);
  static const Duration undoDuration = Duration(seconds: 10);

  /// With a screen reader on, whoever is told of an Undo still has to find
  /// it: a toast with something to press waits a minute for them.
  static const Duration screenReaderActionDuration = Duration(minutes: 1);

  static bool _long(BuildContext context, VoidCallback? onAction) =>
      onAction != null && MediaQuery.accessibleNavigationOf(context);

  static Duration _durationFor(AppToastTone tone) => switch (tone) {
        AppToastTone.success => successDuration,
        AppToastTone.error => errorDuration,
        AppToastTone.info => infoDuration,
      };

  static void _haptic(AppToastTone tone) {
    switch (tone) {
      case AppToastTone.success:
        // Light, not Haptics.success(): these fire dozens of times an errand.
        // A heavy thump on every checked-off item is a nag, not feedback.
        Haptics.light();
      case AppToastTone.error:
        Haptics.failure();
      case AppToastTone.info:
        break;
    }
  }

  static void _show(
    BuildContext context,
    String message,
    AppToastTone tone, {
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
    bool haptic = true,
    bool undo = false,
  }) {
    if (haptic) _haptic(tone);
    // An error or an Undo holds the stage: no moment speaks over it (plan
    // 072, law 10).
    if (tone == AppToastTone.error || undo) {
      MomentDirector.of(context).noteToast(error: tone == AppToastTone.error);
    }
    ScaffoldMessenger.of(context)
      // Without this a burst of confirmations queues up and the user watches
      // them drain one by one, long after the moment has passed.
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          padding: EdgeInsets.zero,
          behavior: SnackBarBehavior.floating,
          // It has to float clear of the edges or its ink offset is sheared
          // off against them and it stops reading as an object on the screen.
          margin: const EdgeInsets.all(MitlistSpacing.space4),
          duration: _long(context, onAction)
              ? screenReaderActionDuration
              : duration ?? _durationFor(tone),
          content: _ToastBody(
            message: message,
            tone: tone,
            actionLabel: actionLabel,
            onAction: onAction,
          ),
        ),
      );
  }
}

class _ToastBody extends StatelessWidget {
  const _ToastBody({
    required this.message,
    required this.tone,
    this.title,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final String? title;
  final AppToastTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// The glyph's colour on the toast's own surface: the deep shades on the
  /// light surface, the bright ones on the dark.
  Color _toneColor(bool isDark) => switch (tone) {
        AppToastTone.success =>
          isDark ? MitlistColors.success400 : MitlistColors.success700,
        AppToastTone.error =>
          isDark ? MitlistColors.error400 : MitlistColors.error600,
        AppToastTone.info =>
          isDark ? MitlistColors.primary400 : MitlistColors.primary700,
      };

  // A circled tick, not a bare tick in a filled square: that read as a
  // ticked checkbox, as if the toast itself could be unticked.
  String get _iconName => switch (tone) {
        AppToastTone.success => 'checkCircle',
        AppToastTone.error => 'exclamationTriangle',
        AppToastTone.info => 'informationCircle',
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    // A control-strength border keeps the toast distinct from the screen it
    // floats over, in both modes.
    final ink = colorScheme.outline;
    final surface =
        isDark ? MitlistColors.neutral900 : MitlistColors.surfacePrimary;

    // No Semantics wrapper here: SnackBar already declares its content a live
    // region. The action is a button of its own in it, not a part of the
    // message that happens to react to a press.
    return Container(
        decoration: BoxDecoration(
          color: surface,
          border: Border.all(color: ink),
          boxShadow: MitlistShadows.lifted,
        ),
        padding: const EdgeInsets.all(MitlistSpacing.space3),
        child: LayoutBuilder(builder: (context, constraints) {
          final action = actionLabel != null && onAction != null
              ? _ToastAction(
                  label: actionLabel!,
                  // Taking the action answers the toast, so it closes; anything
                  // the action shows next takes its place.
                  onPressed: () {
                    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
                    onAction!();
                  },
                  ink: ink,
                )
              : null;
          // Beside the words while they still read there, in two lines; under
          // them on a narrow phone, in a long language or with large text.
          final below = action != null &&
              !_fitsBeside(context, constraints.maxWidth, theme.textTheme);
          final row = Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ExcludeSemantics(
                child: AppIcon(
                  name: _iconName,
                  size: MitlistSpacing.space6,
                  color: _toneColor(isDark),
                ),
              ),
              const SizedBox(width: MitlistSpacing.space3),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title != null)
                      Text(
                        title!,
                        style: theme.textTheme.titleSmall
                            ?.copyWith(color: colorScheme.onSurface),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    Text(
                      message,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: colorScheme.onSurface),
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (action != null && !below) ...[
                const SizedBox(width: MitlistSpacing.space3),
                action,
              ],
            ],
          );
          if (!below) return row;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              row,
              const SizedBox(height: MitlistSpacing.space3),
              action,
            ],
          );
        }));
  }

  /// Whether the message takes at most two lines next to its action.
  bool _fitsBeside(BuildContext context, double width, TextTheme text) {
    final scaler = MediaQuery.textScalerOf(context);
    final base = DefaultTextStyle.of(context).style;
    TextPainter painter(String words, TextStyle? style) => TextPainter(
          text: TextSpan(text: words, style: base.merge(style)),
          textDirection: Directionality.of(context),
          textScaler: scaler,
          maxLines: 2,
        );
    final label = painter(actionLabel!, text.labelLarge)..layout();
    // The button's label, its padding and border, the icon and the gaps.
    final room = width -
        label.width -
        MitlistSpacing.space3 * 2 -
        2 -
        MitlistSpacing.space6 -
        MitlistSpacing.space3 * 2;
    label.dispose();
    if (room <= 0) return false;
    final words = painter(message, text.bodyMedium)..layout(maxWidth: room);
    final fits = !words.didExceedMaxLines;
    words.dispose();
    return fits;
  }
}

/// Deliberately not the primary orange: in this system orange means commit,
/// and the only action a toast offers is taking something back. A neutral key
/// stays legible without claiming to be the main thing
/// on screen.
class _ToastAction extends StatefulWidget {
  const _ToastAction({
    required this.label,
    required this.onPressed,
    required this.ink,
  });

  final String label;
  final VoidCallback onPressed;
  final Color ink;

  @override
  State<_ToastAction> createState() => _ToastActionState();
}

class _ToastActionState extends State<_ToastAction> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    final rest =
        isDark ? MitlistColors.neutral800 : MitlistColors.surfaceSecondary;
    final fill = _pressed
        ? Color.alphaBlend(
            theme.colorScheme.onSurface.withValues(alpha: 0.12), rest)
        : rest;

    return AppTap(
      onTap: widget.onPressed,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      // Fades to its pressed colour.
      child: AnimatedContainer(
        duration: disableAnimations ? Duration.zero : MitlistAnimations.micro,
        curve: MitlistAnimations.easeExit,
        constraints: const BoxConstraints(minHeight: MitlistSpacing.space11),
        padding: const EdgeInsets.symmetric(
          horizontal: MitlistSpacing.space3,
          vertical: MitlistSpacing.space2,
        ),
        decoration: BoxDecoration(
          color: fill,
          border: Border.all(color: widget.ink),
        ),
        alignment: Alignment.center,
        child: Text(
          widget.label,
          style: theme.textTheme.labelLarge
              ?.copyWith(color: theme.colorScheme.onSurface),
        ),
      ),
    );
  }
}
