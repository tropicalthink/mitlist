import 'package:flutter/material.dart';

import '../theme/spacing.dart';
import '../widgets/app_button.dart';
import '../widgets/app_button_pair.dart';
import '../widgets/app_dialog.dart';
import '../l10n/app_localizations.dart';

class SettlementConfirmationDialog extends StatefulWidget {
  const SettlementConfirmationDialog({
    super.key,
    required this.amount,
    required this.payer,
    required this.payee,
    this.payerIsMe = false,
    this.payeeIsMe = false,
  });

  final String amount;
  final String payer;
  final String payee;

  /// Whether the caller is the payer or payee. Decided by user id, not by
  /// comparing a display label with "You", which is translated.
  final bool payerIsMe;
  final bool payeeIsMe;

  static Future<bool?> show({
    required BuildContext context,
    required String amount,
    required String payer,
    required String payee,
    bool payerIsMe = false,
    bool payeeIsMe = false,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    return showAppDialog<bool>(
      context: context,
      title: l10n.sheetSettlementTitle,
      body: SettlementConfirmationDialog(
        amount: amount,
        payer: payer,
        payee: payee,
        payerIsMe: payerIsMe,
        payeeIsMe: payeeIsMe,
      ),
    );
  }

  @override
  State<SettlementConfirmationDialog> createState() =>
      _SettlementConfirmationDialogState();
}

class _SettlementConfirmationDialogState
    extends State<SettlementConfirmationDialog> {
  bool _isConfirming = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final amount = widget.amount;
    final payer = widget.payer;
    final payee = widget.payee;

    final String description;
    if (payer == payee) {
      description = l10n.settlementAlreadySettled(payer);
    } else if (widget.payerIsMe) {
      description = l10n.expenseSuggestYouPay(payee);
    } else if (widget.payeeIsMe) {
      description = l10n.expenseSuggestPaysYou(payer);
    } else {
      description = l10n.expenseSuggestPays(payer, payee);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          amount,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.displayMedium,
        ),
        Padding(
          padding: const EdgeInsets.only(top: MitlistSpacing.xs),
          child: Text(
            description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: MitlistSpacing.xs),
          child: Text(
            l10n.expenseRecordHelper,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ),
        const SizedBox(height: MitlistSpacing.lg),
        AppButtonPair(
          secondary: AppButton(
            variant: AppButtonVariant.outline,
            color: AppButtonColor.neutral,
            size: AppButtonSize.lg,
            text: l10n.commonCancel,
            onPressed:
                _isConfirming ? null : () => Navigator.of(context).pop(false),
          ),
          primary: AppButton(
            variant: AppButtonVariant.solid,
            color: AppButtonColor.success,
            size: AppButtonSize.lg,
            text:
                _isConfirming ? l10n.settlementConfirming : l10n.commonConfirm,
            isLoading: _isConfirming,
            onPressed: _isConfirming || payer == payee
                ? null
                : () {
                    setState(() => _isConfirming = true);
                    Navigator.of(context).pop(true);
                  },
          ),
        ),
      ],
    );
  }
}
