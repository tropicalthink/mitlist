import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/spacing.dart';
import '../../utils/chore_words.dart';
import '../chip.dart';
import '../member_badge.dart';
import '../member_search.dart';

/// Someone of the household, to pick or to pass a turn to: their badge in
/// their own ink and their name, "You" for the reader.
class PersonChip extends StatelessWidget {
  const PersonChip({
    super.key,
    required this.id,
    required this.people,
    required this.onTap,
    this.detail,
    this.selected = false,
    this.semanticLabel,
  });

  final String id;
  final ChorePeople people;
  final VoidCallback onTap;
  final String? detail;
  final bool selected;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => AppChip(
        // Where so many live, first names do not tell them apart.
        label: isBigHousehold(people.living.length) && !people.isMe(id)
            ? people.fullNames[id]!
            : people.called(AppLocalizations.of(context)!, id),
        detail: detail,
        semanticLabel: semanticLabel,
        selected: selected,
        leadingSize: MitlistSpacing.space6,
        leading: MemberBadge(
          userId: id,
          initials: people.initials(id),
          roster: people.names.keys,
        ),
        onSelected: (_) => onTap(),
      );
}
