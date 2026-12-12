import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/spacing.dart';
import 'app_button.dart';
import 'app_icon.dart';
import 'app_input.dart';

/// From this many active members a household is big (a co-living house, a
/// student hall): lists of people get a search field and show a few at a
/// time. Smaller households see every person, as before.
const int kBigHouseholdMembers = 12;

/// How many people a big household's lists show before "Show all".
const int kBigHouseholdShown = 6;

bool isBigHousehold(int activeMembers) => activeMembers >= kBigHouseholdMembers;

/// Past this many active members household settings says, once and quietly,
/// what size mitlist is built for. Not a cap (D-62): nothing is refused.
const int kHouseholdSizeNote = 300;

/// Lower case with the common accents folded, so "zoe" finds "Zoë".
String foldForSearch(String text) {
  const from = 'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyy';
  final out = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    final at = from.indexOf(char);
    out.write(at < 0 ? char : to[at]);
  }
  return out.toString();
}

/// Which people a big household's list shows: every match of [query] (by the
/// start of a name), else the [first] ones (whoever is picked, the person
/// themselves, recent payers) and then the rest in order, up to
/// [kBigHouseholdShown] unless [showAll]. The picked ones always show.
({List<String> shown, int hidden}) bigHouseholdVisible({
  required List<({String id, String name})> people,
  required String query,
  required Iterable<String> first,
  required bool showAll,
}) {
  final q = foldForSearch(query.trim());
  if (q.isNotEmpty) {
    return (
      shown: [
        for (final p in people)
          if (foldForSearch(p.name).split(' ').any((w) => w.startsWith(q)) ||
              foldForSearch(p.name).startsWith(q))
            p.id,
      ],
      hidden: 0,
    );
  }
  final known = {for (final p in people) p.id};
  final ordered = <String>[];
  final seen = <String>{};
  for (final id in first) {
    if (known.contains(id) && seen.add(id)) ordered.add(id);
  }
  final pinned = ordered.length;
  for (final p in people) {
    if (seen.add(p.id)) ordered.add(p.id);
  }
  final limit = showAll
      ? ordered.length
      : (pinned > kBigHouseholdShown ? pinned : kBigHouseholdShown);
  final shown = ordered.take(limit).toList();
  return (shown: shown, hidden: ordered.length - shown.length);
}

/// The search field over a big household's list of people.
class MemberSearchField extends StatelessWidget {
  const MemberSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
      child: AppInput(
        controller: controller,
        hint: l10n.memberSearchHint,
        prefixIcon: const AppIcon(name: 'magnifyingGlass'),
        clearable: true,
        textInputAction: TextInputAction.search,
        onChanged: onChanged,
      ),
    );
  }
}

/// Under a big household's shortened list: "Show all 120", "Show fewer"
/// once open, or "No one by that name" for a search that matched nobody.
class MemberListFooter extends StatelessWidget {
  const MemberListFooter({
    super.key,
    required this.hidden,
    required this.total,
    required this.showAll,
    required this.searching,
    required this.matched,
    required this.onToggle,
  });

  final int hidden;
  final int total;
  final bool showAll;
  final bool searching;
  final int matched;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (searching) {
      if (matched > 0) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
        child: Text(
          l10n.memberSearchNoMatch,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      );
    }
    if (hidden == 0 && !showAll) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.centerLeft,
      child: AppButton(
        text:
            showAll ? l10n.memberListShowFewer : l10n.memberListShowAll(total),
        variant: AppButtonVariant.ghost,
        size: AppButtonSize.sm,
        onPressed: onToggle,
      ),
    );
  }
}

/// A household's people as rows or chips. A small household shows everyone,
/// as before. A big one ([isBigHousehold]) adds a search field and shows the
/// [first] ones (whoever is picked) plus a few more, with "Show all".
class HouseholdPeopleList extends StatefulWidget {
  const HouseholdPeopleList({
    super.key,
    required this.people,
    required this.itemBuilder,
    this.first = const [],
    this.wrap = false,
    this.spacing = MitlistSpacing.xs,
  });

  final List<({String id, String name})> people;
  final Widget Function(BuildContext context, String id) itemBuilder;

  /// Shown first in a big household and never hidden by "Show all".
  final Iterable<String> first;

  /// Chips in a [Wrap] instead of rows in a [Column].
  final bool wrap;
  final double spacing;

  @override
  State<HouseholdPeopleList> createState() => _HouseholdPeopleListState();
}

class _HouseholdPeopleListState extends State<HouseholdPeopleList> {
  final _search = TextEditingController();
  bool _showAll = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final big = isBigHousehold(widget.people.length);
    final ids = big
        ? bigHouseholdVisible(
            people: widget.people,
            query: _search.text,
            first: widget.first,
            showAll: _showAll,
          )
        : (shown: [for (final p in widget.people) p.id], hidden: 0);
    final items = [
      for (final id in ids.shown)
        KeyedSubtree(key: ValueKey(id), child: widget.itemBuilder(context, id)),
    ];
    final list = widget.wrap
        ? Wrap(
            spacing: widget.spacing,
            runSpacing: widget.spacing,
            children: items,
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: items,
          );
    if (!big) return list;
    final searching = _search.text.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MemberSearchField(
          controller: _search,
          onChanged: (_) => setState(() {}),
        ),
        list,
        MemberListFooter(
          hidden: ids.hidden,
          total: widget.people.length,
          showAll: _showAll,
          searching: searching,
          matched: ids.shown.length,
          onToggle: () => setState(() => _showAll = !_showAll),
        ),
      ],
    );
  }
}
