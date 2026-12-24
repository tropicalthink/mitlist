import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../theme/spacing.dart';
import '../utils/calendar_days.dart';
import '../utils/household_seniority.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';

/// "Moved out" about someone who moved in before the reader (D-82): a small
/// sheet that says what happens, a week's notice, before anything does.
/// Answers true when the reader says yes.
class MovedOutSheet extends StatelessWidget {
  const MovedOutSheet({super.key, required this.name, required this.lastDay});

  final String name;

  /// The day they leave unless they answer: today plus
  /// [kMovedOutNoticeDays] (the server sets the real one).
  final DateTime lastDay;

  static Future<bool> show(
    BuildContext context, {
    required String name,
    DateTime? now,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    final today = DateUtils.dateOnly(now ?? DateTime.now());
    final answer = await showAppBottomSheet<bool>(
      context: context,
      title: l10n.movedOutSheetTitle(name),
      body: MovedOutSheet(
        name: name,
        lastDay: addDays(today, kMovedOutNoticeDays),
      ),
    );
    return answer == true;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final day = DateFormat.MMMd(Localizations.localeOf(context).toLanguageTag())
        .format(lastDay);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.movedOutSheetBody(name, day),
          style: theme.textTheme.bodyLarge,
        ),
        const SizedBox(height: MitlistSpacing.sm),
        Text(
          l10n.movedOutSheetMoney,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: MitlistSpacing.lg),
        AppButton(
          key: const ValueKey('moved-out-sheet-confirm'),
          text: l10n.movedOutSheetConfirm,
          onPressed: () => Navigator.of(context).pop(true),
        ),
        const SizedBox(height: MitlistSpacing.sm),
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.ghost,
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ],
    );
  }
}
