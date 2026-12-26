import 'package:flutter/material.dart';
import '../../widgets/app_tap.dart';

import '../../l10n/app_localizations.dart';
import '../../models/group_models.dart';
import '../../theme/spacing.dart';
import '../../theme/typography.dart';
import '../../utils/format_currency.dart';
import '../../moments/moment_director.dart';
import '../../utils/line_split.dart';
import '../../widgets/animated_check_toggle.dart';
import '../../widgets/app_bottom_sheet.dart';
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

/// Up to this many people, every line shows each name to tap; more, and a
/// line shows who it is for and opens a list to pick from.
const int kSplitByItemInlineNames = 6;

class _SplitByItemScreenState extends State<SplitByItemScreen> {
  bool get _manyPeople => widget.members.length > kSplitByItemInlineNames;

  /// "Everyone", "Ana, Mo" or "Ana, Mo +3".
  String _whoLabel(AppLocalizations l10n, Set<String> who) {
    if (who.length == widget.members.length) return l10n.splitByItemEveryone;
    final names = [
      for (final m in widget.members)
        if (who.contains(m.userId)) m.displayName,
    ];
    if (names.length <= 2) return names.join(', ');
    return l10n.splitByItemSomeMore(names.take(2).join(', '), names.length - 2);
  }

  Future<void> _pickPeople(int line) async {
    final l10n = AppLocalizations.of(context)!;
    await showAppBottomSheet<void>(
      context: context,
      title: widget.lines[line].name,
      body: StatefulBuilder(
        builder: (context, setSheetState) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final member in widget.members)
              AppTap(
                button: false,
                ink: true,
                checked: _people[line].contains(member.userId),
                onTap: () {
                  _toggle(line, member.userId);
                  setSheetState(() {});
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(
                    children: [
                      ExcludeFocus(
                        child: ExcludeSemantics(
                          child: AnimatedCheckToggle(
                            value: _people[line].contains(member.userId),
                            onChanged: (_) {
                              _toggle(line, member.userId);
                              setSheetState(() {});
                            },
                          ),
                        ),
                      ),
                      const SizedBox(width: MitlistSpacing.md),
                      Expanded(
                        child: Text(
                          member.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: MitlistSpacing.md),
            AppButton(
              text: l10n.commonDone,
              variant: AppButtonVariant.outline,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }

  late final List<Set<String>> _people = [
    for (final set in widget.initial) {...set},
  ];

  void _toggle(int line, String userId) {
    final who = _people[line];
    // A line is always someone's: the last name stays.
    if (who.contains(userId) && who.length == 1) return;
    MomentDirector.of(context).touch();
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
              _manyPeople ? l10n.splitByItemHintMany : l10n.splitByItemHint,
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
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
                  if (!_manyPeople ||
                      _people.any(
                        (who) =>
                            who.length < widget.members.length &&
                            who.contains(member.userId),
                      ))
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${member.displayName} ',
                            style: textTheme.titleSmall,
                          ),
                          TextSpan(
                            text: formatCurrency(
                              parts[member.userId] ?? 0,
                              widget.currency,
                            ),
                            style: MitlistTypography.figure(
                              color: scheme.onSurface,
                            ),
                          ),
                        ],
                      ),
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
                        style:
                            MitlistTypography.figure(color: scheme.onSurface),
                      ),
                    ],
                  ),
                  const SizedBox(height: MitlistSpacing.xs),
                  if (_manyPeople)
                    AppChip(
                      key: ValueKey('split-by-item-who-$i'),
                      label: _whoLabel(l10n, _people[i]),
                      onSelected: (_) => _pickPeople(i),
                    )
                  else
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
