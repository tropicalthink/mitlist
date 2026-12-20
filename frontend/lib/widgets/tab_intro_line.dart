import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_localizations.dart';
import '../providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import '../theme/spacing.dart';
import 'app_icon.dart';

/// The tabs that teach themselves on a first visit (D-79): one sentence and
/// one real action while the tab has nothing in it yet.
enum TabIntro { chores, money, kitchen }

/// One tab's line in one household.
typedef TabIntroScope = ({TabIntro tab, String groupId});

/// Where a person's "done" with a tab's line is kept: per person and per
/// household, kept across sign-out (it is about what they have learnt).
class TabIntroStore {
  const TabIntroStore._();

  static String key(TabIntro tab, String userId, String groupId) =>
      'tab_intro_done:${tab.name}:$userId:$groupId';

  static Future<bool> isDone(
    TabIntro tab,
    String userId,
    String groupId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(key(tab, userId, groupId)) ?? false;
  }

  static Future<void> markDone(
    TabIntro tab,
    String userId,
    String groupId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key(tab, userId, groupId), true);
  }
}

/// Whether the signed-in person is still owed [TabIntroScope]'s line: until
/// they act on it, dismiss it, or visit the tab with something in it. False
/// signed out or while who they are is unknown.
final tabIntroOwedProvider =
    FutureProvider.autoDispose.family<bool, TabIntroScope>((ref, scope) async {
  final userId = await ref.watch(currentUserIdProvider.future);
  if (userId == null) return false;
  return !await TabIntroStore.isDone(scope.tab, userId, scope.groupId);
});

/// Records [scope]'s line as done for the signed-in person, so it never
/// shows again in that household.
Future<void> markTabIntroDone(WidgetRef ref, TabIntroScope scope) async {
  String? userId;
  try {
    userId = await ref.read(currentUserIdProvider.future);
  } catch (_) {
    // No signed-in person yet: the line stays until one is there to record it for.
  }
  if (userId == null) return;
  await TabIntroStore.markDone(scope.tab, userId, scope.groupId);
  ref.invalidate(tabIntroOwedProvider(scope));
}

/// Whether a tab shows its line now: [areaEmpty] is the tab's own answer
/// (null while it does not know yet, which shows nothing). A visit that finds
/// the area in use settles the line for good, so a household that empties
/// later is not taught again.
bool watchTabIntro(
  WidgetRef ref,
  TabIntroScope? scope, {
  required bool? areaEmpty,
}) {
  if (scope == null || areaEmpty == null) return false;
  final owed = ref.watch(tabIntroOwedProvider(scope)).valueOrNull ?? false;
  if (!owed) return false;
  if (!areaEmpty) {
    unawaited(markTabIntroDone(ref, scope));
    return false;
  }
  return true;
}

/// A tab's first-visit line (D-79): one sentence and one real action, on the
/// screen's surface like a plain row (a hairline under it, no box, never a
/// dialog), with a quiet way to put it away. Part of the screen, so it takes
/// no slot of the prompt budget.
class TabIntroLine extends StatelessWidget {
  const TabIntroLine({
    super.key,
    required this.text,
    required this.action,
    required this.onDismiss,
    this.padding = const EdgeInsets.fromLTRB(
      MitlistSpacing.md,
      MitlistSpacing.sm,
      MitlistSpacing.xs,
      MitlistSpacing.md,
    ),
  });

  /// One sentence.
  final String text;

  /// The one thing to do: an outline or ghost button, or a row of chips.
  final Widget action;
  final VoidCallback onDismiss;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: MitlistSpacing.sm),
                    child: Text(
                      text,
                      style: theme.textTheme.bodyLarge,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: l10n.commonNotNow,
                  onPressed: onDismiss,
                  icon: AppIcon(
                    name: 'xMark',
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: MitlistSpacing.sm),
            Padding(
              padding: const EdgeInsets.only(right: MitlistSpacing.sm),
              child: Align(alignment: Alignment.centerLeft, child: action),
            ),
          ],
        ),
      ),
    );
  }
}
