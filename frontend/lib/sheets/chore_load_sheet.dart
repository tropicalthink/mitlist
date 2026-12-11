import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/chore_models.dart';
import '../theme/spacing.dart';
import '../widgets/app_bottom_sheet.dart';

/// Shows how chore completions are split across the household over a window:
/// each member's effort points (each chore weighed by its effort, 1 to 3) and
/// chores done. Every known member appears, including those at zero, so an
/// uneven load is obvious rather than hidden. From an older server, which
/// only counts chores, it shows counts alone.
class ChoreLoadSheet extends StatelessWidget {
  final List<ChoreLoadEntry> entries;
  final Map<String, String> memberNames;
  final int days;
  final String? myUserId;

  const ChoreLoadSheet({
    super.key,
    required this.entries,
    required this.memberNames,
    this.days = 30,
    this.myUserId,
  });

  static Future<void> show(
    BuildContext context, {
    required List<ChoreLoadEntry> entries,
    required Map<String, String> memberNames,
    int days = 30,
    String? myUserId,
  }) {
    return showAppBottomSheet<void>(
      context: context,
      title: AppLocalizations.of(context)!.choreLoadTitle,
      body: ChoreLoadSheet(
        entries: entries,
        memberNames: memberNames,
        days: days,
        myUserId: myUserId,
      ),
    );
  }

  String _nameFor(String userId, AppLocalizations l10n) {
    final name = memberNames[userId];
    if (name != null && name.isNotEmpty) return name;
    return l10n.choreLedgerSomeone;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    final inPoints =
        entries.isNotEmpty && entries.every((e) => e.points != null);
    // Merge so every known member shows, including those who've done nothing.
    final byMember = <String, ({int count, int points})>{
      for (final id in memberNames.keys) id: (count: 0, points: 0),
    };
    for (final e in entries) {
      byMember[e.userId] = (count: e.completedCount, points: e.points ?? 0);
    }
    int score(({int count, int points}) v) => inPoints ? v.points : v.count;
    final rows = byMember.entries.toList()
      ..sort((a, b) {
        final byScore = score(b.value).compareTo(score(a.value));
        return byScore != 0
            ? byScore
            : _nameFor(a.key, l10n).compareTo(_nameFor(b.key, l10n));
      });

    final total = rows.fold<int>(0, (sum, r) => sum + r.value.count);
    final totalScore = rows.fold<int>(0, (sum, r) => sum + score(r.value));
    final maxScore = rows.isEmpty ? 0 : score(rows.first.value);

    if (total == 0) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.lg),
        child: Text(
          l10n.choreLoadEmpty(days),
          style: textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.choreLoadSummary(total, days),
          style: textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        if (inPoints) ...[
          const SizedBox(height: MitlistSpacing.xs),
          Text(
            l10n.choreLoadPointsExplained,
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: MitlistSpacing.lg),
        for (final row in rows) ...[
          _LoadBar(
            name: _nameFor(row.key, l10n),
            detail: inPoints
                ? '${l10n.choreLoadPoints(row.value.points)} · '
                    '${l10n.choreLoadChores(row.value.count)}'
                : '${row.value.count}',
            score: score(row.value),
            maxScore: maxScore,
            share: totalScore == 0 ? 0 : score(row.value) / totalScore,
            isMe: row.key == myUserId,
          ),
          const SizedBox(height: MitlistSpacing.md),
        ],
      ],
    );
  }
}

class _LoadBar extends StatelessWidget {
  final String name;

  /// What they did: "14 points · 6 chores", or just the count.
  final String detail;
  final int score;
  final int maxScore;
  final double share;

  /// Your own bar carries the brand color; everyone else's stays neutral so
  /// your share is readable at a glance.
  final bool isMe;

  const _LoadBar({
    required this.name,
    required this.detail,
    required this.score,
    required this.maxScore,
    required this.share,
    this.isMe = false,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final fraction = maxScore == 0 ? 0.0 : score / maxScore;
    final isIdle = score == 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                name,
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: isMe ? FontWeight.w700 : null,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: MitlistSpacing.sm),
            Text(
              '$detail · ${(share * 100).round()}%',
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: MitlistSpacing.xs),
        Container(
          height: MitlistSpacing.sm,
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest,
            border: Border.all(color: colorScheme.outlineVariant, width: 1),
          ),
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: isIdle ? 0 : fraction.clamp(0.02, 1.0),
            child: Container(
              color: isMe ? colorScheme.primary : colorScheme.secondary,
            ),
          ),
        ),
      ],
    );
  }
}
