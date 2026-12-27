import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/spacing.dart';
import '../utils/day_words.dart';
import 'whole_words.dart';

/// The words over a part of a list.
class ListHeading extends StatelessWidget {
  const ListHeading(this.text, {super.key, this.first = false});

  final String text;

  /// The page's first heading needs no room above it.
  final bool first;

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Padding(
          padding: EdgeInsets.only(
            top: first ? 0 : MitlistSpacing.lg,
            bottom: MitlistSpacing.xs,
          ),
          child: WholeWords(
            text,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      );
}

/// The day over what happened on it, in every list that goes back in time
/// (the feed, the bell).
class DayHeading extends StatelessWidget {
  const DayHeading(this.day, {super.key, this.first = false});

  final DateTime day;
  final bool first;

  @override
  Widget build(BuildContext context) => ListHeading(
        dayHeading(AppLocalizations.of(context)!, day),
        first: first,
      );
}
