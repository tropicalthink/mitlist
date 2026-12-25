import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/api_config.dart';
import '../../config/api_level.dart';
import '../../config/feedback_config.dart';
import '../../config/iap_config.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/billing_provider.dart';
import '../../providers/group_provider.dart';
import '../../providers/oauth_provider.dart' show serverFitProvider;
import '../../router.dart' show currentGroupIdProvider;
import '../../services/app_version.dart';
import '../../services/server_status_service.dart';
import '../../sheets/feedback_sheet.dart';
import '../../sheets/supporter_sheet.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../utils/active_group_context.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/brand/brand_mark.dart';
import '../../widgets/brand/squirrel_act.dart';
import '../../widgets/brand/squirrel_motion.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/settings_list.dart';

/// About and support (/you/about): Premium and the supporter pack where this
/// server sells them, the feature board and feedback where this build has
/// them, and the app's own details (support page, terms, open data, version,
/// server). Looked up now and then, so it is one row on You.
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.accountAboutSupportRow,
        showStandardActions: false,
      ),
      body: ListView(
        padding: const EdgeInsets.all(MitlistSpacing.md),
        children: [
          const _Masthead(),
          const _PremiumCard(),
          const _SupporterCard(),
          if (FeedbackConfig.isConfigured) ...[
            SettingsSection(
              title: l10n.featureBoardBannerTitle,
              children: [
                SettingsRow(
                  icon: AppIcon(
                    name: 'bolt',
                    color: MitlistTones.of(context).primaryText,
                  ),
                  label: l10n.featureBoardBannerAction,
                  subtitle: l10n.featureBoardBannerBody,
                  subtitleLines: 3,
                  onTap: () => context.pushNamed('featureBoard'),
                ),
                SettingsRow(
                  icon: const AppIcon(name: 'chatBubbleLeftRight'),
                  label: l10n.accountSendFeedback,
                  onTap: () => showFeedbackSheet(context, ref),
                ),
              ],
            ),
            const SizedBox(height: MitlistSpacing.lg),
          ],
          SettingsSection(
            title: l10n.accountAboutSection,
            children: [
              SettingsRow(
                icon: const AppIcon(name: 'heart'),
                label: l10n.accountSupportRow,
                onTap: () => _open(context, 'https://mitlist.me/#support'),
              ),
              SettingsRow(
                icon: const AppIcon(name: 'identification'),
                label: l10n.accountTermsRow,
                onTap: () => _showTermsSheet(context),
              ),
              SettingsRow(
                icon: const AppIcon(name: 'server'),
                label: l10n.accountOpenDataRow,
                onTap: () => _showOpenDataSheet(context),
              ),
              SettingsRow(
                icon: const AppIcon(name: 'informationCircle'),
                label: l10n.accountVersion,
                value: ref.watch(appVersionProvider).valueOrNull,
              ),
              // The way into the phone app for a server of one's own.
              if (ApiConfig.servedByItsOwnServer)
                SettingsRow(
                  icon: const AppIcon(name: 'qrCode'),
                  label: l10n.connectPhoneTitle,
                  onTap: () => context.pushNamed('connect'),
                ),
              const _ServerRow(),
            ],
          ),
        ],
      ),
    );
  }

  static Future<void> _open(BuildContext context, String url) async {
    final launched = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!launched && context.mounted) {
      AppToast.error(
          context, AppLocalizations.of(context)!.commonSomethingWentWrong);
    }
  }

  void _showTermsSheet(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    showAppBottomSheet<void>(
      context: context,
      title: l10n.accountTermsTitle,
      body: Builder(
        builder: (context) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.accountTermsBody,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: MitlistSpacing.md),
            AppButton(
              variant: AppButtonVariant.ghost,
              color: AppButtonColor.neutral,
              text: l10n.legalReadFullText,
              onPressed: () => _open(context, IapConfig.termsUrl),
            ),
          ],
        ),
      ),
    );
  }

  void _showOpenDataSheet(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    showAppBottomSheet<void>(
      context: context,
      title: l10n.accountOpenDataTitle,
      body: Builder(
        builder: (context) => Text(
          l10n.accountOpenDataBody,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
    );
  }
}

/// The server this app talks to; for the person who runs it, the way to how
/// it is doing. Says so when the app and the server are not the same age.
class _ServerRow extends ConsumerWidget {
  const _ServerRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final mine = ref.watch(serverStatusProvider).valueOrNull != null;
    return SettingsRow(
      icon: const AppIcon(name: 'server'),
      label: l10n.accountServerRow,
      value: Uri.tryParse(ApiConfig.baseUrl)?.host ?? ApiConfig.baseUrl,
      subtitle: switch (ref.watch(serverFitProvider)) {
        ServerFit.serverOlder => l10n.serverOlderNote,
        ServerFit.appOlder => l10n.serverAppOlderNote,
        ServerFit.match => null,
      },
      subtitleLines: 3,
      onTap: mine ? () => context.pushNamed('serverStatus') : null,
    );
  }
}

/// Premium status and its entry points. Hidden entirely when the server has
/// no payment provider configured: a self-hosted instance never shows
/// billing.
class _PremiumCard extends ConsumerWidget {
  const _PremiumCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final status = ref.watch(billingStatusProvider).valueOrNull;
    if (status == null || !status.enabled) return const SizedBox.shrink();
    final households = ref.watch(cachedGroupsProvider).valueOrNull ?? const [];
    final sub = status.subscription;
    final theme = Theme.of(context);
    String date(DateTime d) =>
        MaterialLocalizations.of(context).formatMediumDate(d.toLocal());

    // Name the covered household when we can resolve it; a subscription can
    // also be live with no household chosen yet.
    final String body;
    if (sub == null) {
      body = l10n.billingAccountCardFree(status.freeLimit);
    } else {
      final household = households
          .where((h) => h.id == sub.primaryGroupId)
          .map((h) => h.name)
          .firstOrNull;
      body = household == null
          ? l10n.billingAccountCardUnassigned
          : l10n.billingAccountCardActive(household);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.lg),
      child: AppCard(
        variant: AppCardVariant.filled,
        padding: AppCardPadding.md,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIcon(
                    name: 'star', color: MitlistTones.of(context).primaryText),
                const SizedBox(width: MitlistSpacing.sm),
                Expanded(
                  child: Text(
                    l10n.billingAccountCardTitle,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: MitlistSpacing.sm),
            Text(
              body,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (sub?.currentPeriodEnd != null) ...[
              const SizedBox(height: MitlistSpacing.xs),
              Text(
                sub!.cancelAtPeriodEnd
                    ? l10n.billingEndsOn(date(sub.currentPeriodEnd!))
                    : l10n.billingRenewsOn(date(sub.currentPeriodEnd!)),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: MitlistSpacing.md),
            SizedBox(
              width: double.infinity,
              child: AppButton(
                text: sub == null ? l10n.billingSubscribe : l10n.billingManage,
                variant: AppButtonVariant.solid,
                color: AppButtonColor.primary,
                onPressed: sub == null
                    ? () => _openPremiumFlow(context, ref)
                    : () => _openBillingPortal(context, ref),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Opens the premium flow for the active household. Without one there is
  /// nothing to make premium, so the flow is skipped.
  void _openPremiumFlow(BuildContext context, WidgetRef ref) {
    final groupId = resolveActiveGroupId(
      ref.read(cachedGroupsProvider).valueOrNull ?? const [],
      ref.read(currentGroupIdProvider),
    );
    if (groupId == null) return;
    context.pushNamed('premium', pathParameters: {'groupId': groupId});
  }

  Future<void> _openBillingPortal(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final sub = ref.read(billingStatusProvider).valueOrNull?.subscription;
      final String url;
      switch (sub?.provider) {
        case 'apple':
          url = IapConfig.appleManageSubscriptionsUrl;
        case 'google':
          url = IapConfig.googleManageSubscriptionsUrl;
        default:
          final service = await ref.read(billingServiceProvider.future);
          url = await service.openPortal();
      }
      if (!context.mounted) return;
      final launched = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
        webOnlyWindowName: '_self',
      );
      if (!launched && context.mounted) {
        AppToast.error(context, l10n.billingPortalFailed);
      }
    } catch (_) {
      if (!context.mounted) return;
      AppToast.error(context, l10n.billingPortalFailed);
    }
  }
}

/// The squirrel, the name and the line. A tap on the squirrel and it does
/// what the name says ("mit List": with a trick): it is caught, hides the
/// acorn behind its back, whistles, and brings it back. Nothing explains it.
class _Masthead extends StatelessWidget {
  const _Masthead();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(
        top: MitlistSpacing.sm,
        bottom: MitlistSpacing.lg,
      ),
      child: Column(
        children: [
          const SquirrelMotion(act: SquirrelAct.trick, size: 112),
          const SizedBox(height: MitlistSpacing.md),
          const BrandName(height: 30),
          const SizedBox(height: MitlistSpacing.sm),
          Text(
            AppLocalizations.of(context)!.welcomeTagline,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// The one-time supporter pack: a way to pay that gates nothing. Hidden when
/// this server does not sell it, or when this client has no store to buy it
/// through (an Android build against a web-only server).
class _SupporterCard extends ConsumerWidget {
  const _SupporterCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final status = ref.watch(billingStatusProvider).valueOrNull;
    if (status == null || !status.supporterEnabled) {
      return const SizedBox.shrink();
    }
    if (!status.supporter && !billingCheckoutEnabled(status)) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.lg),
      child: AppCard(
        variant: AppCardVariant.filled,
        padding: AppCardPadding.md,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIcon(
                  name: status.supporter ? 'heartSolid' : 'heart',
                  color: MitlistTones.of(context).primaryText,
                ),
                const SizedBox(width: MitlistSpacing.sm),
                Expanded(
                  child: Text(
                    l10n.supporterCardTitle,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: MitlistSpacing.sm),
            Text(
              status.supporter
                  ? l10n.supporterCardActiveBody
                  : l10n.supporterCardBody,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (!status.supporter) ...[
              const SizedBox(height: MitlistSpacing.md),
              SizedBox(
                width: double.infinity,
                child: AppButton(
                  text: l10n.supporterBuy,
                  variant: AppButtonVariant.outline,
                  color: AppButtonColor.primary,
                  onPressed: () => showSupporterSheet(context),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
