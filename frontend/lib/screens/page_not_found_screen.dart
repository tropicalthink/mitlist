import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../l10n/app_localizations.dart';
import '../widgets/app_button.dart';
import '../widgets/empty_state.dart';

/// An address the app has no page for: a mistyped or outdated link.
class PageNotFoundScreen extends StatelessWidget {
  const PageNotFoundScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: AppEmptyState(
            title: l10n.pageNotFoundTitle,
            description: l10n.pageNotFoundDesc,
            action: AppButton(
              variant: AppButtonVariant.outline,
              text: l10n.navHome,
              onPressed: () => context.go('/home'),
            ),
          ),
        ),
      ),
    );
  }
}
