import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../l10n/app_localizations.dart';
import '../models/auth_models.dart';
import '../providers/auth_provider.dart';
import '../providers/oauth_provider.dart';
import '../services/api_error_mapper.dart' show ApiException;
import '../services/pending_guest_conversion.dart';
import '../theme/spacing.dart';
import '../utils/email_address.dart';
import '../utils/friendly_error.dart';
import '../utils/oauth_flow.dart';
import '../utils/open_in_app.dart' show isMobileBrowser;
import '../utils/password_policy.dart';
import '../widgets/alert.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/app_icon.dart';
import '../widgets/app_input.dart';
import '../widgets/app_toast.dart';
import '../widgets/google_logo.dart';
import 'email_verification_sheet.dart';

/// "Keep Home safe" (D-79): a guest saves their account with Google, Apple
/// or an email address and its emailed code, through the same upgrade the
/// You page offers (the server proves the address there). Never in the way:
/// it opens from a quiet line, and closing it changes nothing.
///
/// [title] replaces "Keep {household} safe" where the sheet is not about one
/// household (You).
Future<void> showSaveAccountSheet(
  BuildContext context, {
  required String householdName,
  String? title,
}) {
  final l10n = AppLocalizations.of(context)!;
  return showAppBottomSheet<void>(
    context: context,
    title: title ?? l10n.saveAccountTitle(householdName),
    body: const _SaveAccountBody(),
  );
}

class _SaveAccountBody extends ConsumerStatefulWidget {
  const _SaveAccountBody();

  @override
  ConsumerState<_SaveAccountBody> createState() => _SaveAccountBodyState();
}

class _SaveAccountBodyState extends ConsumerState<_SaveAccountBody> {
  String? _linking;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(emailDownProvider.notifier).askAgain());
    });
  }

  Future<void> _provider(String provider) async {
    setState(() => _linking = provider);
    await linkGuestWithProvider(context, ref, provider);
    if (mounted) setState(() => _linking = null);
  }

  void _inTheApp() {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    unawaited(router.pushNamed('handoverCode'));
  }

  Future<void> _email() async {
    final navigator = Navigator.of(context);
    final saved = await upgradeGuestWithEmail(context, ref);
    if (saved && navigator.mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final providers = ref.watch(oauthProvidersProvider).valueOrNull;
    final google = providers?.google ?? false;
    final apple = providers?.apple ?? false;
    final offersEmail = providers?.password ?? true;
    // No code can be sent at the moment, and the upgrade needs one.
    final emailDown = offersEmail && ref.watch(emailDownProvider);
    final email = offersEmail && !emailDown;
    final busy = _linking != null;
    // In a phone's browser the shortest way to keep it is the app, where they
    // stay the same person; an account can wait until there.
    final toTheApp = isMobileBrowser &&
        (ref.watch(handoverOfferedProvider).valueOrNull ?? false);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          ApiConfig.isWeb ? l10n.saveAccountBodyBrowser : l10n.saveAccountBody,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: MitlistSpacing.md),
        if (toTheApp) ...[
          AppButton(
            text: l10n.saveAccountInApp,
            size: AppButtonSize.lg,
            onPressed: busy ? null : _inTheApp,
          ),
          const SizedBox(height: MitlistSpacing.sm),
        ],
        if (google) ...[
          AppButton(
            text: l10n.authLoginGoogle,
            icon: const GoogleLogo(size: 20),
            variant: AppButtonVariant.outline,
            color: AppButtonColor.neutral,
            size: AppButtonSize.lg,
            isLoading: _linking == 'google',
            onPressed: busy ? null : () => _provider('google'),
          ),
          const SizedBox(height: MitlistSpacing.sm),
        ],
        if (apple) ...[
          AppButton(
            text: l10n.authLoginApple,
            icon: const AppIcon(name: 'apple', size: 20),
            variant: AppButtonVariant.outline,
            color: AppButtonColor.neutral,
            size: AppButtonSize.lg,
            isLoading: _linking == 'apple',
            onPressed: busy ? null : () => _provider('apple'),
          ),
          const SizedBox(height: MitlistSpacing.sm),
        ],
        if (emailDown)
          Semantics(
            liveRegion: true,
            child: AppAlert(
              type: AppAlertType.info,
              message: google || apple
                  ? l10n.authEmailDownOthers
                  : l10n.authEmailDown,
            ),
          ),
        if (email)
          AppButton(
            text: google || apple
                ? l10n.accountUpgradeWithEmail
                : l10n.accountCreateFullAccount,
            variant: google || apple
                ? AppButtonVariant.ghost
                : toTheApp
                    ? AppButtonVariant.outline
                    : AppButtonVariant.solid,
            color: google || apple || toTheApp
                ? AppButtonColor.neutral
                : AppButtonColor.primary,
            size: AppButtonSize.lg,
            onPressed: busy ? null : _email,
          ),
      ],
    );
  }
}

/// Upgrades the signed-in guest through [provider]; the callback screen
/// brings the person back, a full account.
Future<void> linkGuestWithProvider(
  BuildContext context,
  WidgetRef ref,
  String provider,
) async {
  final l10n = AppLocalizations.of(context)!;
  try {
    final authService = await ref.read(authServiceProviderAsync.future);
    final linkToken = await authService.createOAuthLinkToken();
    final launch = await launchOAuthProvider(
      ref,
      provider: provider,
      rememberMe: true,
      linkToken: linkToken,
    );
    if (!context.mounted) return;
    switch (launch.outcome) {
      case OAuthLaunchOutcome.unsupported:
        AppToast.error(context, l10n.authLoginOAuthUnsupported(provider));
      case OAuthLaunchOutcome.completed:
        final callback = Uri.parse(launch.callbackUrl!);
        GoRouter.of(context).go('/auth/callback?${callback.query}');
      case OAuthLaunchOutcome.redirecting:
      case OAuthLaunchOutcome.pendingDeepLink:
      case OAuthLaunchOutcome.cancelled:
        break;
    }
  } catch (e) {
    if (context.mounted) AppToast.error(context, friendlyErrorMessage(e, l10n));
  }
}

/// The email upgrade: the form, then the emailed code. True once the guest
/// is a full account. An address waiting for its code is remembered
/// ([PendingGuestConversion]) so You can ask for the code again later.
/// Someone who mistyped their address starts over with [email] to correct.
Future<bool> upgradeGuestWithEmail(
  BuildContext context,
  WidgetRef ref, {
  String? email,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final conversion = await showAppBottomSheet<GuestConversion>(
    context: context,
    title: l10n.accountCreateAccountTitle,
    body: ConvertGuestBody(email: email),
  );
  if (conversion == null || !context.mounted) return false;
  if (!conversion.upgraded) {
    final auth = await ref.read(authServiceProviderAsync.future);
    final userId = auth.cachedMe?.id;
    final prefs = await SharedPreferences.getInstance();
    if (userId != null) {
      await PendingGuestConversion(
              email: conversion.email, claim: conversion.claim)
          .save(prefs, userId);
    }
    if (!context.mounted) return false;
    final verified = await showEmailVerificationSheet(
      context: context,
      ref: ref,
      email: conversion.email,
      claim: conversion.claim,
      canChangeAddress: true,
    );
    if (!context.mounted) return false;
    if (verified == null) {
      return upgradeGuestWithEmail(context, ref, email: conversion.email);
    }
    if (!verified) {
      AppToast.info(context, l10n.accountVerifyLater);
      return false;
    }
    if (userId != null) await PendingGuestConversion.clear(prefs, userId);
  }
  ref.read(isGuestProvider.notifier).state = false;
  ref.read(authStateProvider.notifier).state = true;
  if (context.mounted) AppToast.success(context, l10n.accountCreatedWelcome);
  return true;
}

/// What the email upgrade sheet answers: the address the guest gave, the
/// claim its emailed code proves, and whether the server made the guest a
/// full account at once (no email provider, so no code).
typedef GuestConversion = ({String email, String? claim, bool upgraded});

/// The email upgrade form. Owns its fields so they live exactly as long as
/// the sheet does, closing animation included; pops with the conversion the
/// server answered.
class ConvertGuestBody extends ConsumerStatefulWidget {
  const ConvertGuestBody({super.key, this.email});

  /// What stands in the email field.
  final String? email;

  @override
  ConsumerState<ConvertGuestBody> createState() => _ConvertGuestBodyState();
}

class _ConvertGuestBodyState extends ConsumerState<ConvertGuestBody> {
  final _nameCtrl = TextEditingController();
  late final _emailCtrl = TextEditingController(text: widget.email);
  final _passCtrl = TextEditingController();
  String? _error;
  bool _isConverting = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context)!;
    final name = _nameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final password = _passCtrl.text;
    if (name.isEmpty || email.isEmpty || password.isEmpty) {
      setState(() => _error = l10n.accountFillAllFields);
      return;
    }
    // The server refuses both, and a refusal reads less plainly.
    if (!looksLikeEmail(email)) {
      setState(() => _error = l10n.authEmailInvalid);
      return;
    }
    if (!PasswordPolicy.isSatisfied(password)) {
      setState(() => _error = l10n.authSignupPasswordMinLength);
      return;
    }
    if (PasswordPolicy.isTooLong(password)) {
      setState(() => _error = l10n.authPasswordTooLong);
      return;
    }
    setState(() {
      _isConverting = true;
      _error = null;
    });
    try {
      final authSvc = await ref.read(authServiceProviderAsync.future);
      final parts = name.split(' ');
      final pair = await authSvc.convertGuest(ConvertGuestRequest(
        email: email,
        password: password,
        firstName: parts.first,
        lastName: parts.length > 1 ? parts.sublist(1).join(' ') : '',
      ));
      if (!mounted) return;
      // Decided by the account the server answered with: a v1.0.5 server
      // answers no claim either, but keeps the guest until the code is in.
      Navigator.of(context).pop<GuestConversion>(
        (
          email: email,
          claim: pair.claim,
          upgraded: pair.user?.isGuest == false
        ),
      );
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException && e.isEmailDown) {
        ref.read(emailDownProvider.notifier).refused();
      }
      setState(() {
        _isConverting = false;
        // 409: the address already belongs to an account.
        _error = e is ApiException && e.code == 'conflict'
            ? l10n.authSignupEmailTaken
            : friendlyErrorMessage(e, l10n);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppInput(
          label: l10n.accountYourName,
          hint: l10n.accountYourNameHint,
          controller: _nameCtrl,
          textInputAction: TextInputAction.next,
          maxLength: 100,
        ),
        const SizedBox(height: MitlistSpacing.md),
        AppInput(
          label: l10n.accountEmail,
          hint: l10n.accountEmailHint,
          controller: _emailCtrl,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          maxLength: 200,
        ),
        const SizedBox(height: MitlistSpacing.md),
        AppInput(
          label: l10n.accountPassword,
          controller: _passCtrl,
          obscureText: true,
          textInputAction: TextInputAction.done,
          maxLength: 128,
        ),
        if (_error != null) ...[
          const SizedBox(height: MitlistSpacing.sm),
          AppAlert(type: AppAlertType.error, message: _error!),
        ],
        const SizedBox(height: MitlistSpacing.lg),
        AppButton(
          text: _isConverting
              ? l10n.accountCreatingAccount
              : l10n.accountCreateAccount,
          variant: AppButtonVariant.solid,
          color: AppButtonColor.primary,
          size: AppButtonSize.lg,
          isLoading: _isConverting,
          onPressed: _isConverting ? null : _submit,
        ),
      ],
    );
  }
}
