import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/group_provider.dart';
import '../router.dart' show currentGroupIdProvider;
import '../utils/active_group_context.dart';

/// How long a household counts as new: its name shows under the titles,
/// and its lists say who shares them ([ListPeopleLine]).
const kNewHouseholdWindow = Duration(days: 7);

/// The household name shown under a title (a tab's, a list's) for
/// [groupId], or the active household when null: for someone in two or more
/// households, to tell them apart, and in a household's first week, so a
/// person who started with a list learns it belongs to a household they can
/// share (D-79). Otherwise nothing: one settled household needs no label.
final householdNameUnderTitleProvider =
    Provider.family<String?, String?>((ref, groupId) {
  final groups = ref.watch(cachedGroupsProvider).valueOrNull;
  if (groups == null || groups.isEmpty) return null;
  final id = groupId ??
      resolveActiveGroupId(groups, ref.watch(currentGroupIdProvider));
  final group = groups.where((g) => g.id == id).firstOrNull;
  if (group == null) return null;
  final isNew =
      DateTime.now().difference(group.createdAt) < kNewHouseholdWindow;
  return groups.length >= 2 || isNew ? group.name : null;
});

/// The name a tab shows under its title ([householdNameUnderTitleProvider]
/// for the active household).
final tabHouseholdNameProvider = Provider<String?>(
    (ref) => ref.watch(householdNameUnderTitleProvider(null)));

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
