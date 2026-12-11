import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/group_provider.dart';
import '../router.dart' show currentGroupIdProvider;
import '../utils/active_group_context.dart';

/// The name a tab shows under its title: the active household's, and only
/// for someone in two or more households. With one household there is
/// nothing to tell apart, so the tab stays as it was.
final tabHouseholdNameProvider = Provider<String?>((ref) {
  final groups = ref.watch(cachedGroupsProvider).valueOrNull;
  if (groups == null || groups.length < 2) return null;
  final activeId =
      resolveActiveGroupId(groups, ref.watch(currentGroupIdProvider));
  for (final group in groups) {
    if (group.id == activeId) return group.name;
  }
  return null;
});

/// A tab's app bar title with the active household's name under it, small
/// and quiet, when [tabHouseholdNameProvider] has one.
class HouseholdTabTitle extends ConsumerWidget {
  const HouseholdTabTitle({
    super.key,
    required this.title,
    required this.centered,
  });

  final Widget title;

  /// Whether the app bar centres its title (iOS); the name lines up with it.
  final bool centered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(tabHouseholdNameProvider);
    if (name == null) return title;
    final theme = Theme.of(context);
    // Flexible lines: at a large text size the toolbar's height clips the
    // name rather than overflowing the bar.
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        Flexible(child: title),
        Flexible(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
