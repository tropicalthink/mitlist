import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../providers/auth_provider.dart';
import '../providers/oauth_provider.dart';
import '../services/prompt_budget.dart';
import '../theme/spacing.dart';
import '../utils/friendly_error.dart';
import '../utils/haptics.dart';
import 'app_button.dart';
import 'app_toast.dart';
import '../router_redirect.dart';

/// "Continue as guest": creates a guest account and queues the post-auth hop
/// to household setup (or to an invite, when one is being carried). The one
/// implementation every first-run surface shares, so the guest door behaves
/// the same wherever it is offered.
class GuestContinueButton extends ConsumerStatefulWidget {
  const GuestContinueButton({
    super.key,
    this.inviteCode,
    this.showFootnote = true,
    this.footnoteColor,
    this.quiet = false,
  });

  /// An invite code to honour after the guest session exists.
  final String? inviteCode;

  /// Whether to print the "no sign-up needed" line under the button.
  final bool showFootnote;

  /// Footnote ink; defaults to the surface foreground so it reads on both
  /// paper and cork.
  final Color? footnoteColor;

  /// One centred line, "Just looking? Continue as guest", for a screen whose
  /// account doors are the main path (the account step).
  final bool quiet;

  @override
  ConsumerState<GuestContinueButton> createState() =>
      _GuestContinueButtonState();
}

class _GuestContinueButtonState extends ConsumerState<GuestContinueButton> {
  bool _loading = false;

  Future<void> _continue() async {
    unawaited(Haptics.light());
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final authService = await ref.read(authServiceProviderAsync.future);
      final made = await authService.createGuest(inviteCode: widget.inviteCode);
      ref.read(promptBudgetProvider).markFirstRun();
      final invite = widget.inviteCode;
      if (invite != null && invite.isNotEmpty) {
        ref.read(pendingAuthNavigationProvider.notifier).state =
            acceptInvitePath(invite);
      } else {
        ref.read(pendingAuthNavigationProvider.notifier).state = '/onboarding';
        ref.read(newAccountProvider.notifier).state = !made.cameBack;
      }
      ref.read(authStateProvider.notifier).state = true;
      ref.read(isGuestProvider.notifier).state = made.user?.isGuest ?? true;
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // A server that takes no new accounts (or only invited ones, and there is
    // no invite) would refuse the guest too.
    final signup = ref.watch(oauthProvidersProvider).valueOrNull?.signup ??
        SignupMode.open;
    final invite = widget.inviteCode;
    if (signupRefusal(signup,
            hasInvite: invite != null && invite.trim().isNotEmpty) !=
        null) {
      return const SizedBox.shrink();
    }
    final label =
        _loading ? l10n.welcomeGuestLoading : l10n.welcomeContinueAsGuest;
    if (widget.quiet) {
      final textTheme = Theme.of(context).textTheme;
      final muted = Theme.of(context).colorScheme.onSurfaceVariant;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                l10n.authSignupGuestPrompt,
                style: textTheme.bodySmall?.copyWith(color: muted),
              ),
              AppButton(
                text: label,
                variant: AppButtonVariant.ghost,
                color: AppButtonColor.neutral,
                size: AppButtonSize.sm,
                onPressed: _loading ? null : _continue,
              ),
            ],
          ),
          if (widget.showFootnote)
            Text(
              l10n.welcomeGuestFootnote,
              style: textTheme.bodySmall?.copyWith(color: muted),
              textAlign: TextAlign.center,
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppButton(
          text:
              _loading ? l10n.welcomeGuestLoading : l10n.welcomeContinueAsGuest,
          variant: AppButtonVariant.ghost,
          // Neutral ink, not the orange accent: mid-tone orange on mid-tone
          // cork fails contrast.
          color: AppButtonColor.neutral,
          size: AppButtonSize.lg,
          onPressed: _loading ? null : _continue,
        ),
        if (widget.showFootnote) ...[
          const SizedBox(height: MitlistSpacing.sm),
          Text(
            l10n.welcomeGuestFootnote,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: widget.footnoteColor ??
                      Theme.of(context).colorScheme.onSurface,
                ),
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }
}
