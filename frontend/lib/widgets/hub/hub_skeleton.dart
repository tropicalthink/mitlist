import 'package:flutter/material.dart';

import '../../theme/spacing.dart';
import '../app_card.dart';
import '../skeleton.dart';

/// Home while its first load is in flight: the same blocks in the same places
/// as the real page (Needs you, the pinwall's two notes, activity rows), so
/// nothing jumps when the data arrives.
class HubSkeleton extends StatelessWidget {
  const HubSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    Widget needsYouRow() => const Padding(
          padding: EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppSkeleton(width: 48, height: 10),
                    SizedBox(height: MitlistSpacing.xs),
                    AppSkeleton(width: 150, height: 14),
                    SizedBox(height: MitlistSpacing.xs),
                    AppSkeleton(width: 96, height: 10),
                  ],
                ),
              ),
              SizedBox(width: MitlistSpacing.md),
              AppSkeleton(width: 72, height: 44),
            ],
          ),
        );

    Widget activityRow() => const Padding(
          padding: EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
          child: Row(
            children: [
              ClipOval(child: AppSkeleton(width: 36, height: 36)),
              SizedBox(width: MitlistSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppSkeleton(width: 80, height: 10),
                    SizedBox(height: MitlistSpacing.xs),
                    AppSkeleton(width: 180, height: 14),
                  ],
                ),
              ),
            ],
          ),
        );

    return CustomScrollView(
      physics: const NeverScrollableScrollPhysics(),
      slivers: [
        SliverAppBar(
          pinned: true,
          elevation: 0,
          backgroundColor: Theme.of(context).colorScheme.surface,
          title: const AppSkeleton(width: 140, height: 18),
        ),
        SliverPadding(
          padding: const EdgeInsets.all(MitlistSpacing.md),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              AppCard(
                highlight: true,
                padding: AppCardPadding.md,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const AppSkeleton(width: 96, height: 16),
                    const SizedBox(height: MitlistSpacing.sm),
                    needsYouRow(),
                    needsYouRow(),
                    needsYouRow(),
                  ],
                ),
              ),
              const SizedBox(height: MitlistSpacing.lg),
              const AppSkeleton(width: 80, height: 16),
              const SizedBox(height: MitlistSpacing.md),
              const Row(
                children: [
                  Expanded(
                    child: AppSkeleton(width: double.infinity, height: 120),
                  ),
                  SizedBox(width: MitlistSpacing.md),
                  Expanded(
                    child: AppSkeleton(width: double.infinity, height: 120),
                  ),
                ],
              ),
              const SizedBox(height: MitlistSpacing.lg),
              const AppSkeleton(width: 80, height: 16),
              const SizedBox(height: MitlistSpacing.sm),
              activityRow(),
              activityRow(),
            ]),
          ),
        ),
      ],
    );
  }
}
