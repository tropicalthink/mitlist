import 'package:flutter/material.dart';

import '../../theme/spacing.dart';
import '../skeleton.dart';

/// Home while its first load is in flight: the same blocks in the same places
/// as the real page on most days (the rows, the pinwall's two notes, the
/// feed), so nothing jumps when the data arrives.
class HubSkeleton extends StatelessWidget {
  const HubSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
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
            delegate: SliverChildListDelegate(const [
              RowSkeleton(),
              RowSkeleton(),
              RowSkeleton(),
              SizedBox(height: MitlistSpacing.lg),
              AppSkeleton(width: 80, height: 16),
              SizedBox(height: MitlistSpacing.md),
              Row(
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
              SizedBox(height: MitlistSpacing.lg),
              AppSkeleton(width: 80, height: 16),
              SizedBox(height: MitlistSpacing.sm),
              RowSkeleton(leading: MitlistSpacing.space9),
              RowSkeleton(leading: MitlistSpacing.space9),
            ]),
          ),
        ),
      ],
    );
  }
}
