import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/auth_provider.dart';
import '../../providers/home_widgets_provider.dart';
import '../../providers/widget_discovery_provider.dart';
import '../../screens/you/widgets_screen.dart' show activeHouseholdName;
import '../../services/prompt_budget.dart';
import '../../services/widgets/home_widget_kind.dart';
import '../../services/widgets/widget_promo.dart';
import '../../theme/spacing.dart';
import '../app_bottom_sheet.dart';
import '../app_button.dart';
import '../app_icon.dart';
import '../home_widget_preview.dart';
import '../../utils/silent_failure.dart';

enum WidgetPromoChoice { add, notNow }

/// Notes a visit to a list's screen and, when this is at least the third
/// list visit this week ([ListVisitLog]), offers the home screen widgets as
/// [WidgetPromoDecision] allows, recording the showing. The list screen calls
/// it once per visit, with its own [context]; resolves whether the sheet was
/// shown.
///
/// The visit is noted whatever happens next, so a visit that could not show
/// the offer still counts toward the next one. Nothing is shown while
/// another route (a sheet, a dialog, a pushed page) is on top of the list,
/// while the keyboard is up (the person is typing into the list: the offer
/// waits for a visit that is not mid-task), or when the session's one
/// unasked prompt is taken ([AppPrompt.widgetPromo], claimed right before
/// the sheet opens).
Future<bool> noteListVisitAndMaybeOfferWidgets(
  BuildContext context,
  WidgetRef ref,
) async {
  final now = ref.read(widgetPromoClockProvider)();
  final List<DateTime> visits;
  try {
    visits = await ListVisitStore.noteVisit(now);
  } catch (_) {
    return false;
  }
  final bridge = ref.read(widgetBridgeProvider);
  if (!bridge.isSupported || !ref.read(authStateProvider)) return false;
  if (visits.length < ListVisitLog.needed) return false;
  if (!ref.read(promptBudgetProvider).hasRoom) return false;
  final lastShownAt = await WidgetPromoStore.lastShownAt();
  List<String>? installed;
  try {
    installed = await ref.read(installedHomeWidgetsProvider.future);
  } catch (_) {
    installed = null;
  }
  final show = WidgetPromoDecision.shouldShow(
    now: now,
    lastShownAt: lastShownAt,
    installedKinds: installed,
    supported: bridge.isSupported,
    listVisitsThisWeek: visits.length,
  );
  if (!show || !context.mounted) return false;
  // The list is on screen and on top, and nobody is typing into it.
  if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
  if (!TickerMode.valuesOf(context).enabled) return false;
  // The window's own insets: a Scaffold hides the keyboard from its body's
  // MediaQuery, and the caller's context may be inside one.
  if (View.of(context).viewInsets.bottom > 0) return false;
  if (!ref.read(promptBudgetProvider).tryClaim(AppPrompt.widgetPromo)) {
    return false;
  }
  // Recorded before it opens: an app killed with the sheet up has shown it.
  await WidgetPromoStore.markShown(now);
  if (!context.mounted) return true;
  await showWidgetPromoSheet(context, ref);
  return true;
}

/// The promo sheet itself; "Add" then pins the shopping list widget
/// (Android) or opens the Widgets page.
Future<void> showWidgetPromoSheet(BuildContext context, WidgetRef ref) async {
  final l10n = AppLocalizations.of(context)!;
  final choice = await showAppBottomSheet<WidgetPromoChoice>(
    context: context,
    title: l10n.widgetsPageTitle,
    body: const _WidgetPromoBody(),
  );
  if (choice != WidgetPromoChoice.add || !context.mounted) return;
  await addHomeWidget(context, ref, HomeWidgetKind.shoppingList);
}

/// One tap to put [kind] on the home screen where the launcher can pin it;
/// the Widgets page with its steps everywhere else, or when pinning fails.
Future<void> addHomeWidget(
  BuildContext context,
  WidgetRef ref,
  HomeWidgetKind kind,
) async {
  if (ref.read(homeWidgetPlatformProvider) == TargetPlatform.android) {
    var canPin = false;
    try {
      canPin = await ref.read(pinWidgetSupportedProvider.future);
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    if (canPin && await ref.read(widgetBridgeProvider).pinWidget(kind.id)) {
      return;
    }
  }
  if (context.mounted) await context.pushNamed('widgets');
}

class _WidgetPromoBody extends ConsumerWidget {
  const _WidgetPromoBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canPin =
        ref.watch(homeWidgetPlatformProvider) == TargetPlatform.android &&
            (ref.watch(pinWidgetSupportedProvider).valueOrNull ?? false);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(MitlistSpacing.lg),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: HomeWidgetPreview(
            kind: HomeWidgetKind.shoppingList,
            householdName: activeHouseholdName(ref),
          ),
        ),
        const SizedBox(height: MitlistSpacing.lg),
        Text(
          l10n.widgetPromoHeadline,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: MitlistSpacing.sm),
        Text(l10n.widgetPromoBody, style: theme.textTheme.bodyMedium),
        const SizedBox(height: MitlistSpacing.lg),
        AppButton(
          key: const ValueKey('widgetPromo-add'),
          text: canPin ? l10n.widgetPromoAdd : l10n.widgetPromoShowMe,
          icon: AppIcon(
            name: canPin ? 'plus' : 'devicePhoneMobile',
            size: 18,
          ),
          onPressed: () => Navigator.of(context).pop(WidgetPromoChoice.add),
        ),
        const SizedBox(height: MitlistSpacing.sm),
        AppButton(
          key: const ValueKey('widgetPromo-notNow'),
          text: l10n.widgetPromoNotNow,
          variant: AppButtonVariant.ghost,
          color: AppButtonColor.neutral,
          onPressed: () => Navigator.of(context).pop(WidgetPromoChoice.notNow),
        ),
        const SizedBox(height: MitlistSpacing.sm),
      ],
    );
  }
}
