import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/animations.dart';
import '../../../theme/spacing.dart';
import '../../../theme/theme.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/app_button_pair.dart';
import '../../../widgets/skeleton.dart';
import '../expense_format.dart';

/// The full-width balance header: "you owe" / "you are owed", the amount, and
/// a "Settle up" button when a suggested payment involves the current user,
/// else a line on the household's open balances.
/// Tapping the header opens the settlements tab when other suggestions exist.
class ExpenseBalanceCard extends StatelessWidget {
  final double balance;
  final String currency;
  final Color balanceColor;
  final bool isLoading;
  final int openBalanceCount;
  final int suggestionCount;
  final VoidCallback? onTap;
  final VoidCallback? onSettleUp;

  /// Opens the breakdown of the balance; null hides the link to it.
  final VoidCallback? onExplain;

  const ExpenseBalanceCard({
    super.key,
    required this.balance,
    required this.currency,
    required this.balanceColor,
    required this.isLoading,
    required this.openBalanceCount,
    required this.suggestionCount,
    this.onTap,
    this.onSettleUp,
    this.onExplain,
  });

  String _headline(AppLocalizations l10n) {
    if (balance > 0) return l10n.expenseYouAreOwed;
    if (balance < 0) return l10n.expenseYouOwe;
    return l10n.expenseAllSquare;
  }

  String _description(AppLocalizations l10n) {
    if (suggestionCount > 0) {
      return l10n.expenseSuggestedPayments(suggestionCount);
    }
    if (openBalanceCount > 0) {
      return l10n.expenseOpenBalances(openBalanceCount);
    }
    return l10n.expenseNoOneOwes;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    if (isLoading) {
      return const Padding(
        padding: EdgeInsets.all(MitlistSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppSkeleton(
              width: MitlistSpacing.space14 * 2,
              height: MitlistSpacing.space3,
            ),
            SizedBox(height: MitlistSpacing.sm),
            AppSkeleton(
              width: MitlistSpacing.space16 * 2,
              height: MitlistSpacing.space8,
            ),
          ],
        ),
      );
    }

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _headline(l10n),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: textTheme.titleSmall,
        ),
        const SizedBox(height: MitlistSpacing.xs),
        // A new balance (a payment confirmed, an expense added) counts over
        // to its value instead of jumping, so the change is seen; reduced
        // motion shows it at once.
        TweenAnimationBuilder<double>(
          tween: Tween<double>(end: balance.abs()),
          duration: MitlistAnimations.resolve(context, MitlistAnimations.slow),
          curve: MitlistAnimations.easeMove,
          builder: (context, value, _) => Text(
            formatExpenseCurrency(value, currency: currency),
            key: const ValueKey('expense-balance-amount'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.headlineMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
              color: balanceColor,
            ),
          ),
        ),
        // With a Settle up button the button says it; the line would only
        // repeat it.
        if (onSettleUp == null) ...[
          const SizedBox(height: MitlistSpacing.xs),
          Text(
            _description(l10n),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (onExplain != null)
          // A labelled way in to "why this number", where the number is.
          InkWell(
            onTap: onExplain,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      l10n.balanceExplainLink,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyMedium?.copyWith(
                        color: MitlistTones.of(context).primaryText,
                      ),
                    ),
                  ),
                  AppIcon(
                    name: 'chevronRight',
                    size: 18,
                    color: MitlistTones.of(context).primaryText,
                  ),
                ],
              ),
            ),
          ),
      ],
    );

    final settleUp = onSettleUp == null
        ? null
        // Outline: the add button is the screen's one solid button.
        : AppButton(
            text: l10n.expenseSettleUp,
            variant: AppButtonVariant.outline,
            onPressed: onSettleUp,
          );
    // Large text needs the whole width for the amount; the button goes under.
    final stacked = MediaQuery.textScalerOf(context).scale(1) >
        AppButtonPair.stackAboveTextScale;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(MitlistSpacing.md),
        child: stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  details,
                  if (settleUp != null) ...[
                    const SizedBox(height: MitlistSpacing.md),
                    settleUp,
                  ],
                ],
              )
            : Row(
                children: [
                  Expanded(child: details),
                  if (settleUp != null) ...[
                    const SizedBox(width: MitlistSpacing.md),
                    settleUp,
                  ],
                ],
              ),
      ),
    );
  }
}
