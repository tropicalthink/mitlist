import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../moments/pieces/ink_flow.dart';
import '../../../moments/pieces/rolling_figure.dart';
import '../../../theme/animations.dart';
import '../../../theme/spacing.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/app_tap.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/app_button_pair.dart';
import '../../../widgets/skeleton.dart';
import '../expense_format.dart';

/// The full-width balance header: "you owe" / "you are owed", the amount, and
/// a "Settle up" button when something of the reader's waits, else a line on
/// the household's open balances. A press on it says how it adds up.
///
/// A new balance rolls to its value like an odometer (plan 072): [onRolled]
/// is the frame its last digit locks. When the person's balance reached
/// zero during this visit ([even]), the two people's inks meet in a bar
/// under the figure and the moment's words take the line under it.
class ExpenseBalanceCard extends StatelessWidget {
  final double balance;
  final String currency;
  final Color balanceColor;
  final bool isLoading;
  final int openBalanceCount;
  final int suggestionCount;

  /// A payment to the reader waits for their answer.
  final bool needsMyAnswer;

  /// A payment the reader made waits for the other side.
  final bool awaitingAnswer;
  final VoidCallback? onSettleUp;

  /// Opens how the balance adds up; null when there is nothing to add.
  final VoidCallback? onExplain;

  /// The figure finished rolling to a new balance.
  final VoidCallback? onRolled;

  /// The balance reached zero during this visit.
  final BalanceEvenLine? even;

  /// The figure rolls from this balance to [balance] (plan 072, thread 2:
  /// Money opened after a shop's expense moved it).
  final double? rollFrom;

  /// A thread's words under the figure: the shop that moved it ("+
  /// Groceries, Tuesday"), what a receipt did.
  final String? note;

  /// Expenses added, edited or deleted offline are not in [balance] yet: it
  /// never says "All square" over them.
  final bool uncounted;

  const ExpenseBalanceCard({
    super.key,
    required this.balance,
    required this.currency,
    required this.balanceColor,
    required this.isLoading,
    required this.openBalanceCount,
    required this.suggestionCount,
    this.needsMyAnswer = false,
    this.awaitingAnswer = false,
    this.onSettleUp,
    this.onExplain,
    this.onRolled,
    this.even,
    this.rollFrom,
    this.note,
    this.uncounted = false,
    this.listsPayments = false,
  });

  /// The payments stand under the card, so it need not say that there are
  /// some.
  final bool listsPayments;

  String _headline(AppLocalizations l10n) {
    if (balance > 0) return l10n.expenseYouAreOwed;
    if (balance < 0) return l10n.expenseYouOwe;
    return uncounted
        ? l10n.expenseBalanceUncountedTitle
        : l10n.expenseAllSquare;
  }

  String _description(AppLocalizations l10n) {
    final words = even?.words;
    if (words != null) return words;
    // The balance moves only once a payment is confirmed, so say what it
    // waits for rather than repeat that something is open.
    if (needsMyAnswer) return l10n.expenseSettlementNeedsYou;
    if (suggestionCount > 0) {
      return l10n.expenseSuggestedPayments(suggestionCount);
    }
    if (awaitingAnswer) return l10n.expenseSettlementWaiting;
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

    final details = TapWords(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  _headline(l10n),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleSmall,
                ),
              ),
              if (onExplain != null)
                AppIcon(
                  name: 'chevronRight',
                  size: MitlistSpacing.space5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
            ],
          ),
          const SizedBox(height: MitlistSpacing.xs),
          // A new balance (a payment confirmed, an expense added) rolls to its
          // value instead of jumping, so the change is seen; reduced motion
          // shows it at once.
          // Smaller before a big sum loses its currency to a second line.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: RollingFigure(
              key: const ValueKey('expense-balance-amount'),
              text: formatExpenseCurrency(balance.abs(), currency: currency),
              from: rollFrom == null
                  ? null
                  : formatExpenseCurrency(rollFrom!.abs(), currency: currency),
              onLocked: onRolled,
              style: textTheme.headlineMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
                color: balanceColor,
              ),
            ),
          ),
          if (even case final even?) ...[
            const SizedBox(height: MitlistSpacing.xs),
            _EvenBar(key: const ValueKey('balance-even-bar'), even: even),
          ],
          if (note case final note?) ...[
            const SizedBox(height: MitlistSpacing.xs),
            Text(
              note,
              key: const ValueKey('balance-thread-note'),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          // With a Settle up button the button says it; the line would only
          // repeat it.
          if (uncounted) ...[
            const SizedBox(height: MitlistSpacing.xs),
            Text(
              l10n.expenseBalanceUncounted,
              key: const ValueKey('balance-uncounted'),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ] else if (even?.words != null ||
              !listsPayments && (onSettleUp == null || needsMyAnswer)) ...[
            const SizedBox(height: MitlistSpacing.xs),
            AnimatedSwitcher(
              duration:
                  MitlistAnimations.resolve(context, MitlistAnimations.medium),
              child: Text(
                _description(l10n),
                key: ValueKey(even?.words != null),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ],
      ),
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
    return AppTapAround(
      ink: true,
      onTap: onExplain,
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

/// A balance that reached zero during this visit (plan 072, Closed): the
/// person's ink and the other person's, and the moment's words when the
/// director let it speak. [inkB] is null when they were even with several
/// people: then only the words say it.
@immutable
class BalanceEvenLine {
  const BalanceEvenLine({
    required this.inkA,
    this.inkB,
    this.words,
    this.play = true,
  });

  final Color inkA;
  final Color? inkB;
  final String? words;

  /// The inks flow together now (false: already met).
  final bool play;
}

/// The two inks meeting in a thin bar under the figure. The flow (the
/// [InkFlow] shader) plays once and stops; at rest it is one painted bar.
class _EvenBar extends StatefulWidget {
  const _EvenBar({super.key, required this.even});

  final BalanceEvenLine even;

  @override
  State<_EvenBar> createState() => _EvenBarState();
}

class _EvenBarState extends State<_EvenBar> {
  late bool _met = !widget.even.play;

  @override
  void initState() {
    super.initState();
    if (!_met) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _met = true);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final inkB = widget.even.inkB;
    if (inkB == null) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: InkFlow(
        inkA: widget.even.inkA,
        inkB: inkB,
        met: _met,
        height: MitlistSpacing.xs,
      ),
    );
  }
}
