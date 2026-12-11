// The household summary pinned above the notes: the index card of stats
// and tonight's dinner ticket.

import 'dart:async';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/meal_plan_provider.dart';
import '../../providers/pinwall_provider.dart';
import '../../theme/colors.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../theme/typography.dart';
import '../../l10n/app_localizations.dart';
import '../../utils/haptics.dart';
import '../../utils/meal_entry_label.dart';
import '../../widgets/app_button.dart';
import '../../widgets/hub/pinned_memo_card.dart';
import '../../widgets/pinwall/pinwall_stat_rows.dart';
import 'pinwall_board_layout.dart';

/// Realistic drop shadow so summary artifacts read as physical paper resting
/// on the cork, a touch heavier than the sticky notes.
List<BoxShadow> _boardArtifactShadow(bool dark) => [
      BoxShadow(
        color: MitlistColors.neutral950.withValues(alpha: dark ? 0.5 : 0.22),
        blurRadius: 16,
        offset: const Offset(5, 9),
      ),
    ];

/// The household summary, redesigned as a pinned **manila index card**: a
/// ruled filing card with a red margin rule and a row of folder tabs, each
/// line a tappable stat that jumps to its tab.
class BoardStatsCard extends ConsumerWidget {
  const BoardStatsCard({
    super.key,
    required this.groupId,
    required this.currentUserId,
    required this.dark,
  });

  final String groupId;
  final String? currentUserId;
  final bool dark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final paper =
        dark ? MitlistColors.composerBgDark : MitlistColors.composerBgLight;
    final border = dark
        ? MitlistColors.composerBorderDark
        : MitlistColors.composerBorderLight;
    final ink = dark
        ? MitlistColors.surfaceSoft.withValues(alpha: 0.92)
        : MitlistColors.pinwallNoteTextLight;
    final muted = ink.withValues(alpha: 0.5);
    final rule = border.withValues(alpha: dark ? 0.5 : 0.75);
    final marginRule = scheme.error.withValues(alpha: dark ? 0.45 : 0.4);

    // ── Reminders (optional row; no hub equivalent) ─────────────────────────
    final reminders = ref.watch(pinwallPostsByGroupProvider(groupId));
    final reminderCount =
        reminders.valueOrNull?.where((p) => p.remindAt != null).length ?? 0;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: BoardLayout.summaryStatsW,
          decoration: BoxDecoration(
            color: paper,
            borderRadius: BorderRadius.circular(MitlistTheme.radiusMd),
            border: Border.all(color: border, width: 1.5),
            boxShadow: _boardArtifactShadow(dark),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header band: folder tabs + "This week".
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  MitlistSpacing.md,
                  MitlistSpacing.md,
                  MitlistSpacing.md,
                  MitlistSpacing.sm,
                ),
                child: Row(
                  children: [
                    _FolderTab(color: scheme.secondary),
                    const SizedBox(width: 6),
                    _FolderTab(color: scheme.tertiary),
                    const SizedBox(width: 6),
                    _FolderTab(color: scheme.primary),
                    const SizedBox(width: MitlistSpacing.sm),
                    Flexible(
                      child: Text(
                        l10n.choreSectionThisWeek.toUpperCase(),
                        style: textTheme.labelMedium?.copyWith(
                          color: muted,
                          letterSpacing: 1.5,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              // Ruled body with the red margin rule.
              Stack(
                children: [
                  Positioned(
                    top: 0,
                    bottom: 0,
                    left: 52,
                    child: Container(width: 1.5, color: marginRule),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PinwallChoresStatRow(
                        groupId: groupId,
                        style: PinwallStatRowStyle.indexCard,
                        ink: ink,
                        muted: muted,
                        rule: rule,
                      ),
                      PinwallFinanceStatRow(
                        groupId: groupId,
                        currentUserId: currentUserId,
                        style: PinwallStatRowStyle.indexCard,
                        ink: ink,
                        muted: muted,
                        rule: rule,
                      ),
                      PinwallListsStatRow(
                        groupId: groupId,
                        style: PinwallStatRowStyle.indexCard,
                        ink: ink,
                        muted: muted,
                        rule: reminderCount > 0 ? rule : Colors.transparent,
                      ),
                      if (reminderCount > 0)
                        PinwallStatRow(
                          style: PinwallStatRowStyle.indexCard,
                          icon: Icons.alarm_outlined,
                          label: l10n.hubStatsReminders,
                          value: '$reminderCount',
                          subtitle: reminderCount == 1
                              ? l10n.hubStatsPinwallReminder
                              : l10n.hubStatsPinwallReminders,
                          accent: scheme.primary,
                          rule: Colors.transparent,
                          ink: ink,
                          muted: muted,
                          onTap: null,
                        ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
        Positioned(
          top: -14,
          left: 0,
          right: 0,
          child: Center(
            child: PinwallPushpin(
              headColor: scheme.secondary,
              size: const Size(26, 32),
            ),
          ),
        ),
      ],
    );
  }
}

/// A small folder-divider tab drawn at the top of the index card.
class _FolderTab extends StatelessWidget {
  const _FolderTab({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 7,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.85),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
      ),
    );
  }
}

/// Tonight's meal, redesigned as a pinned **dinner ticket** — a perforated
/// coupon with a colored stub, the dish, and a Cook action.
class BoardTonightTicket extends ConsumerWidget {
  const BoardTonightTicket(
      {super.key, required this.groupId, required this.dark});

  final String groupId;
  final bool dark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final paper =
        dark ? MitlistColors.composerBgDark : MitlistColors.composerBgLight;
    final border = dark
        ? MitlistColors.composerBorderDark
        : MitlistColors.composerBorderLight;
    final boardBg =
        dark ? MitlistColors.pinwallBoardDark : MitlistColors.pinwallBoard;
    final ink = dark
        ? MitlistColors.surfaceSoft.withValues(alpha: 0.92)
        : MitlistColors.pinwallNoteTextLight;
    final muted = ink.withValues(alpha: 0.55);
    final accent = scheme.tertiary;

    final async = ref.watch(todayMealPlansProvider(groupId));
    final meals = async.valueOrNull;

    // Resolve the meal to feature (dinner → breakfast → lunch → first).
    TodayMeal? selected;
    if (meals != null && meals.isNotEmpty) {
      for (final slot in const ['dinner', 'breakfast', 'lunch']) {
        selected = meals.firstWhereOrNull((m) => m.plan.slot == slot);
        if (selected != null) {
          break;
        }
      }
      selected ??= meals.first;
    }

    final String eyebrow;
    switch (selected?.plan.slot) {
      case 'breakfast':
        eyebrow = l10n.tonightBreakfast;
      case 'lunch':
        eyebrow = l10n.tonightLunch;
      default:
        eyebrow = l10n.tonightHeader;
    }

    final hasMeal = selected != null;
    final title = hasMeal
        ? (mealTitle(selected.plan.entry, selected.recipe?.title, l10n) ??
            l10n.tonightRecipe)
        : l10n.tonightNothingPlanned;
    // Leftovers open the recipe they reuse; only a recipe meal is cooked.
    final recipeId = selected?.plan.entry.recipeId;
    final cookedId = selected?.plan.cookedRecipeId;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: BoardLayout.summaryTonightW,
          decoration: BoxDecoration(
            color: paper,
            borderRadius: BorderRadius.circular(MitlistTheme.radiusMd),
            border: Border.all(color: border, width: 1.5),
            boxShadow: _boardArtifactShadow(dark),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Colored ticket header stub.
              Container(
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: dark ? 0.28 : 0.16),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(MitlistTheme.radiusMd - 1.5),
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(
                  MitlistSpacing.md,
                  MitlistSpacing.sm,
                  MitlistSpacing.md,
                  MitlistSpacing.sm,
                ),
                child: Row(
                  children: [
                    Icon(Icons.restaurant_outlined, size: 15, color: accent),
                    const SizedBox(width: MitlistSpacing.xs),
                    Flexible(
                      child: Text(
                        eyebrow.toUpperCase(),
                        style: textTheme.labelMedium?.copyWith(
                          color: accent,
                          letterSpacing: 1.4,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  MitlistSpacing.md,
                  MitlistSpacing.md,
                  MitlistSpacing.md,
                  MitlistSpacing.sm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GestureDetector(
                      onTap: recipeId != null
                          ? () {
                              unawaited(Haptics.light());
                              context.pushNamed(
                                'recipeDetail',
                                pathParameters: {'recipeId': recipeId},
                              );
                            }
                          : null,
                      child: Text(
                        title,
                        style: textTheme.titleLarge?.copyWith(color: ink),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (cookedId != null) ...[
                      const SizedBox(height: MitlistSpacing.xs),
                      Text(
                        l10n.recipeServesLabel(selected!.plan.servings),
                        style: MitlistTypography.figure(color: muted),
                      ),
                    ],
                  ],
                ),
              ),
              // Perforated tear line with punch holes.
              SizedBox(
                height: 14,
                child: CustomPaint(
                  painter: _PerforationPainter(
                    dashColor: border,
                    holeColor: boardBg,
                  ),
                ),
              ),
              // Stub footer with the action.
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  MitlistSpacing.md,
                  MitlistSpacing.xs,
                  MitlistSpacing.md,
                  MitlistSpacing.md,
                ),
                child: Row(
                  children: [
                    const Spacer(),
                    if (cookedId != null)
                      AppButton(
                        text: l10n.tonightCook,
                        size: AppButtonSize.sm,
                        onPressed: () {
                          unawaited(Haptics.light());
                          context.pushNamed(
                            'recipeCook',
                            pathParameters: {'recipeId': cookedId},
                          );
                        },
                      )
                    else if (!hasMeal)
                      AppButton(
                        text: l10n.tonightPlanDinner,
                        variant: AppButtonVariant.outline,
                        size: AppButtonSize.sm,
                        onPressed: () {
                          unawaited(Haptics.light());
                          context.pushNamed('mealPlan');
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Positioned(
          top: -14,
          left: 0,
          right: 0,
          child: Center(
            child: PinwallPushpin(
              headColor: scheme.tertiary,
              size: const Size(26, 32),
            ),
          ),
        ),
      ],
    );
  }
}

/// Dashed horizontal tear line with a punched hole at each end, giving the
/// tonight card its torn-ticket silhouette.
class _PerforationPainter extends CustomPainter {
  const _PerforationPainter({required this.dashColor, required this.holeColor});

  final Color dashColor;
  final Color holeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;

    final dash = Paint()
      ..color = dashColor
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    const dashW = 6.0;
    const gap = 5.0;
    for (var x = 14.0; x < size.width - 14; x += dashW + gap) {
      canvas.drawLine(Offset(x, y), Offset(x + dashW, y), dash);
    }

    // Punch holes that bite into each edge.
    final hole = Paint()..color = holeColor;
    canvas.drawCircle(Offset(0, y), 7, hole);
    canvas.drawCircle(Offset(size.width, y), 7, hole);
  }

  @override
  bool shouldRepaint(_PerforationPainter old) =>
      old.dashColor != dashColor || old.holeColor != holeColor;
}

// ─── Overlay chip ─────────────────────────────────────────────────────────────
