import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../l10n/app_localizations.dart';
import '../models/group_models.dart';
import '../providers/finance_provider.dart';
import '../providers/oauth_provider.dart' show serverFeaturesProvider;
import '../theme/spacing.dart';
import 'link_row.dart';
import 'settings_list.dart';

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
    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.lg),
      child: SettingsSection(
        title: l10n.formerHouseholdsSection,
        children: [
          for (final h in former)
            LinkRow(
              icon: 'homeOutline',
              label: l10n.formerMoneyTitle(h.name),
              onTap: () => context.pushNamed(
                'formerHouseholdMoney',
                queryParameters: {
                  'id': h.id,
                  'name': h.name,
                  'currency': h.currency,
                },
              ),
            ),
        ],
      ),
    );
  }
}
