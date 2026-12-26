import 'package:clock/clock.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/app_localizations.dart';
import '../../models/weekly_summary_models.dart';
import '../../providers/weekly_summary_provider.dart';
import '../../utils/week_story_text.dart';
import '../../theme/spacing.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/app_refresh.dart';
import '../../widgets/link_row.dart';
import '../../widgets/row_group.dart';

/// The household's week in review, opened from the weekly digest notification.
///
/// Deliberately a root-level route rather than a tab: it is reached from the
/// notification inbox, which also sits outside the shell. Pushing a
/// shell-branch route from there re-instantiates the shell and duplicates the
/// branch navigator GlobalKeys — see `utils/notification_navigation.dart`.
class WeeklySummaryScreen extends ConsumerWidget {
  const WeeklySummaryScreen({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final summary = ref.watch(weeklySummaryProvider(groupId));

    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.weeklySummaryTitle,
        // Opened from a notification there is no page under it.
        leading: MitlistBackButton(
            onPressed: () =>
                context.canPop() ? context.pop() : context.goNamed('home')),
      ),
      body: AppRefresh(
        onRefresh: () async {
          ref.invalidate(weeklySummaryProvider(groupId));
          try {
            await ref.read(weeklySummaryProvider(groupId).future);
          } catch (_) {
            // A failed refresh already lands in summary.when(error:); letting
            // it escape here would be an unhandled async exception.
          }
        },
        child: summary.when(
          loading: () => const _WeeklySummarySkeleton(),
          error: (_, __) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(MitlistSpacing.md),
            children: [
              const SizedBox(height: MitlistSpacing.xl),
              AppEmptyState(
                title: l10n.weeklySummaryLoadFailed,
                description: l10n.weeklySummaryTryAgain,
                action: AppButton(
                  text: l10n.commonRetry,
                  onPressed: () =>
                      ref.invalidate(weeklySummaryProvider(groupId)),
                ),
              ),
            ],
          ),
          data: (data) => _WeeklySummaryBody(summary: data),
        ),
      ),
    );
  }
}

class _WeeklySummaryBody extends StatelessWidget {
  const _WeeklySummaryBody({required this.summary});

  final WeeklySummary summary;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // An older server sends counts only: its chores done are the one count
    // that means the same thing.
    final story = summary.story ??
        WeekStory(
          choresDone: summary.categories
                  .where((c) => c.category == 'chores')
                  .firstOrNull
                  ?.count ??
              0,
        );
    final done = weekStoryDone(story, l10n);
    final ahead = weekStoryAhead(story, l10n, clock.now());

    if (done.isEmpty && ahead.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(MitlistSpacing.md),
        children: [
          const SizedBox(height: MitlistSpacing.xl),
          AppEmptyState(
            title: l10n.weeklySummaryEmptyTitle,
            description: l10n.weeklySummaryEmptyBody,
            action: AppButton(
              text: l10n.weeklySummaryOpenHousehold,
              icon: const AppIcon(name: 'arrowRight'),
              // goNamed, not pushNamed: 'home' lives inside the stateful
              // shell and pushing it from this root-level route duplicates
              // the branch navigator keys.
              onPressed: () => context.goNamed('home'),
            ),
          ),
        ],
      );
    }

    // The week as the Monday push tells it: what got done, what is coming.
    // Plain lines; no totals, streaks or percentages.
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(MitlistSpacing.md),
      children: [
        RowGroup(
          title: l10n.weekStoryLastWeekHeader,
          children: [
            for (final line in done.isEmpty ? [l10n.weekStoryQuietWeek] : done)
              LinkRow(label: line),
          ],
        ),
        const SizedBox(height: MitlistSpacing.xl),
        RowGroup(
          title: l10n.weekStoryThisWeekHeader,
          children: [
            for (final line
                in ahead.isEmpty ? [l10n.weekStoryNothingAhead] : ahead)
              LinkRow(label: line),
          ],
        ),
        const SizedBox(height: MitlistSpacing.xl),
      ],
    );
  }
}

class _WeeklySummarySkeleton extends StatelessWidget {
  const _WeeklySummarySkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(MitlistSpacing.md),
      children: const [
        AppSkeleton(
            width: double.infinity,
            height: 220,
            borderRadius: AppSkeletonRadius.sm),
        SizedBox(height: MitlistSpacing.md),
        AppSkeleton(
            width: double.infinity,
            height: 150,
            borderRadius: AppSkeletonRadius.sm),
        SizedBox(height: MitlistSpacing.md),
        AppSkeleton(
            width: double.infinity,
            height: 220,
            borderRadius: AppSkeletonRadius.sm),
      ],
    );
  }
}
