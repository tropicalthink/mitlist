import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../l10n/app_localizations.dart';
import '../models/group_models.dart';
import '../providers/finance_provider.dart';
import '../providers/oauth_provider.dart' show serverFeaturesProvider;
import '../theme/spacing.dart';
import 'app_card.dart';
import 'app_divider.dart';
import 'app_icon.dart';

/// The households the reader left where their money still is (D-82); none
/// on a server without `household_seniority`.
final formerHouseholdsProvider =
    FutureProvider.autoDispose<List<FormerHousehold>>((ref) async {
  final features = await ref.watch(serverFeaturesProvider.future);
  if (!features.householdSeniority) return const [];
  final svc = await ref.read(financeServiceProviderAsync.future);
  return svc.listFormerHouseholds();
});

/// You: "Households you left", one row per household, each opening the
/// reader's money there. Nothing when there are none.
class FormerHouseholdsCard extends ConsumerWidget {
  const FormerHouseholdsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final former = ref.watch(formerHouseholdsProvider).valueOrNull ?? const [];
    if (former.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(
              left: MitlistSpacing.xs,
              bottom: MitlistSpacing.sm,
            ),
            child: Semantics(
              header: true,
              child: Text(
                l10n.formerHouseholdsSection,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          ),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < former.length; i++) ...[
                  if (i > 0) const AppDivider(),
                  _row(context, former[i], l10n),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, FormerHousehold h, AppLocalizations l10n) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: () => context.pushNamed(
          'formerHouseholdMoney',
          queryParameters: {'id': h.id, 'name': h.name, 'currency': h.currency},
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
            child: Row(
              children: [
                AppIcon(
                  name: 'homeOutline',
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: MitlistSpacing.md),
                Expanded(
                  child: Text(
                    l10n.formerMoneyTitle(h.name),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                AppIcon(
                  name: 'chevronRight',
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
