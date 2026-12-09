import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/billing_models.dart';
import '../../theme/spacing.dart';

/// The delete-account confirmation text. A subscription bought in the App
/// Store or Google Play keeps renewing after the account is gone (no server
/// can cancel it), so a subscriber is told to cancel it there first. A web
/// subscription is cancelled by the server.
class DeleteAccountBody extends StatelessWidget {
  const DeleteAccountBody({super.key, this.subscription});

  /// The person's live subscription, if any.
  final BillingSubscription? subscription;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final sub = subscription;
    final storeWarning = sub == null || sub.cancelAtPeriodEnd
        ? null
        : switch (sub.provider) {
            'apple' => l10n.accountDeleteAppStoreWarning,
            'google' => l10n.accountDeletePlayWarning,
            _ => null,
          };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.accountDeleteAccountBody),
        if (storeWarning != null) ...[
          const SizedBox(height: MitlistSpacing.sm),
          Text(
            storeWarning,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
      ],
    );
  }
}
