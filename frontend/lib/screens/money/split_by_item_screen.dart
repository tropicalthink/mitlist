import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/group_models.dart';
import '../../theme/spacing.dart';
import '../../theme/typography.dart';
import '../../utils/format_currency.dart';
import '../../utils/haptics.dart';
import '../../utils/line_split.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_divider.dart';
import '../../widgets/chip.dart';
import '../../widgets/mitlist_app_bar.dart';

/// Says who each line of an itemised expense is for. Every line starts with
/// the people [initial] gives (what the household chose before, else
/// everyone); a tap on a name adds or removes them. Each person's part is
/// shown as it changes; Done returns the people per line.
class SplitByItemScreen extends StatefulWidget {
  const SplitByItemScreen({
    super.key,
    required this.lines,
    required this.members,
    required this.initial,
    required this.totalCents,
    required this.currency,
  });

  final List<ExpenseLine> lines;
  final List<GroupMemberProfile> members;
  final List<Set<String>> initial;
  final int totalCents;
  final String currency;

  static Future<List<Set<String>>?> open(
    BuildContext context, {
    required List<ExpenseLine> lines,
    required List<GroupMemberProfile> members,
    required List<Set<String>> initial,
    required int totalCents,
    required String currency,
  }) =>
      Navigator.of(context).push<List<Set<String>>>(
        MaterialPageRoute(
          builder: (_) => SplitByItemScreen(
            lines: lines,
            members: members,
            initial: initial,
            totalCents: totalCents,
            currency: currency,
          ),
        ),
      );

  @override
  State<SplitByItemScreen> createState() => _SplitByItemScreenState();
}

class _SplitByItemScreenState extends State<SplitByItemScreen> {
  late final List<Set<String>> _people = [
    for (final set in widget.initial) {...set},
  ];

  void _toggle(int line, String userId) {
    final who = _people[line];
    // A line is always someone's: the last name stays.
    if (who.contains(userId) && who.length == 1) return;
    Haptics.selection();
    setState(() {
      if (!who.remove(userId)) who.add(userId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final parts = lineSplitAmounts(widget.lines, _people, widget.totalCents);
    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.splitByItemTitle,
        showStandardActions: false,
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.md),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
            child: Text(
              l10n.splitByItemHint,
              style: textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: MitlistSpacing.md),
          // Each person's part, as it stands.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
            child: Wrap(
              spacing: MitlistSpacing.md,
              runSpacing: MitlistSpacing.xs,
              children: [
                for (final member in widget.members)
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(
                        text: '${member.displayName} ',
                        style: textTheme.titleSmall,
                      ),
                      TextSpan(
                        text: formatCurrency(
                            parts[member.userId] ?? 0, widget.currency),
                        style: MitlistTypography.money(color: scheme.onSurface),
                      ),
                    ]),
                    key: ValueKey('split-by-item-part-${member.userId}'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: MitlistSpacing.md),
          const AppDivider(),
          for (var i = 0; i < widget.lines.length; i++) ...[
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: MitlistSpacing.md,
                vertical: MitlistSpacing.sm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          widget.lines[i].name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodyLarge,
                        ),
                      ),
                      const SizedBox(width: MitlistSpacing.sm),
                      Text(
                        formatCurrency(widget.lines[i].cents, widget.currency),
                        maxLines: 1,
                        style: MitlistTypography.money(color: scheme.onSurface),
                      ),
                    ],
                  ),
                  const SizedBox(height: MitlistSpacing.xs),
                  Wrap(
                    spacing: MitlistSpacing.xs,
                    runSpacing: MitlistSpacing.xs,
                    children: [
                      for (final member in widget.members)
                        AppChip(
                          label: member.displayName,
                          selected: _people[i].contains(member.userId),
                          onSelected: (_) => _toggle(i, member.userId),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const AppDivider(),
          ],
          const SizedBox(height: MitlistSpacing.xl),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(MitlistSpacing.md),
          child: AppButton(
            text: l10n.commonDone,
            onPressed: () => Navigator.of(context).pop(_people),
          ),
        ),
      ),
    );
  }
}
