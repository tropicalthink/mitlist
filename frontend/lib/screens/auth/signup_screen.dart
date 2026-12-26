import 'dart:async';

import 'package:flutter/material.dart';
import 'auth_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../config/iap_config.dart';
import '../../l10n/app_localizations.dart';
import '../../models/auth_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/oauth_provider.dart';
import '../../theme/animations.dart';
import '../../services/api_error_mapper.dart';
import '../../theme/spacing.dart';
import '../../widgets/alert.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_button.dart';
import '../../widgets/google_logo.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/guest_continue_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_input.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/email_delay_note.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/password_requirements.dart';
import '../../widgets/password_strength_bar.dart';
import '../../utils/oauth_flow.dart';
import '../../utils/password_policy.dart';
import '../../services/product_events.dart';
import '../../services/prompt_budget.dart';
import '../../router_redirect.dart';
import 'auth_error_messages.dart';
import '../../widgets/spinner.dart';

class SignupScreen extends ConsumerStatefulWidget {
  const SignupScreen({super.key});

  @override
  ConsumerState<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends ConsumerState<SignupScreen>
    with WidgetsBindingObserver, OAuthLaunchHandler {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _verificationController = TextEditingController();
  final _nameFocus = FocusNode();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  final _verificationFocus = FocusNode();

  bool _isLoading = false;
  bool _isSuccess = false;
  bool _awaitingVerification = false;

  /// The claim [register] made, sent back with the code and any resend.
  String? _claim;
  bool _redirectedToLogin = false;

  /// Whether the name + email + password form is unfolded. It starts
  /// folded behind a button whenever OAuth is on offer, so the provider
  /// buttons stay the headline.
  bool _showEmailForm = false;
  String? _errorMessage;
  String? _nameError;
  String? _emailError;
  String? _passwordError;

  AppLocalizations get l10n => AppLocalizations.of(context)!;

  @override
  void showOAuthError(String? message) {
    if (!mounted) return;
    setState(() => _errorMessage = message);
  }

  void _unfoldEmailForm() {
    setState(() => _showEmailForm = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nameFocus.requestFocus();
    });
  }

  void _goToLogin() {
    final invite = inviteCode;
    if (invite != null && invite.isNotEmpty) {
      context.goNamed('login', queryParameters: {'invite': invite});
    } else {
      context.goNamed('login');
    }
  }

  @override
  void initState() {
    super.initState();
    _passwordController.addListener(_onPasswordChanged);
    _verificationController.addListener(_onCodeChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(emailDownProvider.notifier).askAgain());
    });
  }

  /// Said by a server that cannot send the code at the moment. The typed
  /// form stays; the note above it and the other ways come with it.
  bool _emailRefused(Object e) {
    if (e is! ApiException || !e.isEmailDown) return false;
    ref.read(emailDownProvider.notifier).refused();
    return true;
  }

  void _onPasswordChanged() => setState(() {});

  /// The emailed code without the spaces a paste or a careful typist adds;
  /// the server compares it in upper case.
  String get _code {
    final code = _verificationController.text.replaceAll(RegExp(r'\s'), '');
    return code.toUpperCase();
  }

  /// Codes are 8 characters: once all of them are in, verify without
  /// waiting for a tap (plans/066).
  void _onCodeChanged() {
    if (_awaitingVerification &&
        !_isLoading &&
        !_isSuccess &&
        _code.length == 8) {
      unawaited(_verifyEmail());
    }
  }

  /// "Continue with email" elsewhere already chose email: open the form
  /// instead of offering the providers a second time.
  bool get _emailChosen =>
      GoRouter.maybeOf(context) != null &&
      GoRouterState.of(context).uri.queryParameters['email'] == '1';

  @override
  void dispose() {
    _passwordController.removeListener(_onPasswordChanged);
    _verificationController.removeListener(_onCodeChanged);
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _verificationController.dispose();
    _nameFocus.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _verificationFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_awaitingVerification) {
      await _verifyEmail();
      return;
    }
    setState(() {
      _errorMessage = null;
      _nameError = null;
      _emailError = null;
      _passwordError = null;
    });

    final name = _nameController.text.trim();
    final email = _emailController.text.trim();
    // Never trim a password: leading and trailing spaces are legitimate
    // characters, and silently stripping them here would store something
    // different from what the user typed.
    final password = _passwordController.text;

    if (name.isEmpty || email.isEmpty || password.isEmpty) {
      setState(() {
        _errorMessage = l10n.authSignupFillAllFields;
        if (name.isEmpty) _nameError = l10n.authSignupNameRequired;
        if (email.isEmpty) _emailError = l10n.authSignupEmailRequired;
        if (password.isEmpty) _passwordError = l10n.authSignupPasswordRequired;
      });
      return;
    }

    // No "confirm password" field (plans/048 stage 6): the field's eye
    // button shows what was typed, which catches the same typos without a
    // second field.
    final passwordError = !PasswordPolicy.isSatisfied(password)
        ? l10n.authSignupPasswordMinLength
        : PasswordPolicy.isTooLong(password)
            ? l10n.authPasswordTooLong
            : null;
    if (passwordError != null) {
      setState(() => _passwordError = passwordError);
      _passwordFocus.requestFocus();
      return;
    }

    setState(() => _isLoading = true);

    try {
      // Get the auth service
      final authService = await ref.read(authServiceProviderAsync.future);

      // Split name into first and last name
      final nameParts = name.split(' ');
      final firstName = nameParts.isNotEmpty ? nameParts[0] : name;
      final lastName =
          nameParts.length > 1 ? nameParts.sublist(1).join(' ') : '';

      // Make actual API call
      final request = RegisterRequest(
        email: email,
        password: password,
        firstName: firstName,
        lastName: lastName,
        inviteCode: inviteCode,
      );
      final result = await authService.register(request);
      if (!mounted) return;
      if (result.session != null) {
        // A server without an email provider cannot send a code, so it
        // signed the account in already; there is nothing to verify.
        _trackSignupCompleted();
        await _completeSignup();
        return;
      }
      setState(() {
        _isLoading = false;
        _awaitingVerification = true;
        _claim = result.claim;
        _errorMessage = null;
      });
      _verificationFocus.requestFocus();
      return;
    } catch (e) {
      if (!mounted || _emailRefused(e)) return;
      setState(() {
        // Only a server without email reports a taken address (with email
        // it answers every sign-up alike and sends the code instead).
        _errorMessage = e is ApiException && e.code == 'conflict'
            ? l10n.authSignupEmailTaken
            : authErrorMessage(e, l10n);
      });
    } finally {
      if (mounted && !_isSuccess) setState(() => _isLoading = false);
    }
  }

  Future<void> _verifyEmail() async {
    final code = _code;
    if (code.isEmpty) {
      setState(() => _errorMessage = l10n.authVerifyCodeRequired);
      return;
    }
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final authService = await ref.read(authServiceProviderAsync.future);
      await authService.verifyEmail(code, claim: _claim);
      _trackSignupCompleted();
      if (!mounted) return;
      await _completeSignup();
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage =
            authErrorMessage(e, l10n, refused: l10n.authVerifyInvalid));
      }
    } finally {
      if (mounted && !_isSuccess) setState(() => _isLoading = false);
    }
  }

  void _trackSignupCompleted() {
    final invited = inviteCode != null && inviteCode!.isNotEmpty;
    ProductEvents.instance.track(
      ProductEventName.signupCompleted,
      props: {'method': 'email', 'path': invited ? 'invite' : 'direct'},
    );
  }

  /// Verified and signed in: show the checkmark, then hand over to
  /// household setup (or the invite that brought them here).
  Future<void> _completeSignup() async {
    setState(() {
      _isLoading = false;
      _isSuccess = true;
    });
    await Future.delayed(MitlistAnimations.authSuccessHold);
    if (!mounted) return;
    final invite = inviteCode;
    final joining = invite != null && invite.isNotEmpty;
    ref.read(promptBudgetProvider).markFirstRun();
    ref.read(pendingAuthNavigationProvider.notifier).state =
        joining ? acceptInvitePath(invite) : '/onboarding';
    if (!joining) ref.read(newAccountProvider.notifier).state = true;
    ref.read(authStateProvider.notifier).state = true;
  }

  /// Back to the form, with everything still in it but the code: a mistyped
  /// address is the one thing to correct.
  void _otherAddress() {
    setState(() {
      _awaitingVerification = false;
      _claim = null;
      _errorMessage = null;
      _verificationController.clear();
    });
    _emailFocus.requestFocus();
  }

  Future<void> _resendVerification() async {
    setState(() => _errorMessage = null);
    try {
      final authService = await ref.read(authServiceProviderAsync.future);
      await authService.resendEmailVerification(
        _emailController.text.trim(),
        claim: _claim,
      );
      if (mounted) {
        setState(() => _errorMessage = l10n.authVerifySent);
      }
    } catch (e) {
      if (!mounted || _emailRefused(e)) return;
      setState(() => _errorMessage = authErrorMessage(e, l10n));
    }
  }

  void _showLegalSheet({
    required String title,
    required List<String> paragraphs,
    required String fullTextUrl,
  }) {
    final l10n = AppLocalizations.of(context)!;
    showAppBottomSheet(
      context: context,
      title: title,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < paragraphs.length; i++) ...[
            Text(paragraphs[i]),
            if (i < paragraphs.length - 1)
              const SizedBox(height: MitlistSpacing.md),
          ],
          const SizedBox(height: MitlistSpacing.md),
          // The sheet is a summary; the binding text lives on the website.
          AppButton(
            variant: AppButtonVariant.ghost,
            color: AppButtonColor.neutral,
            text: l10n.legalReadFullText,
            onPressed: () => _openLegalUrl(fullTextUrl),
          ),
        ],
      ),
    );
  }

  Future<void> _openLegalUrl(String value) async {
    final launched = await launchUrl(
      Uri.parse(value),
      mode: LaunchMode.externalApplication,
    );
    if (!launched && mounted) {
      AppToast.error(
          context, AppLocalizations.of(context)!.commonSomethingWentWrong);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Registration here is email + password. A server without it signs new
    // people up through Google or Apple, which live on the login screen.
    final providers = ref.watch(oauthProvidersProvider).valueOrNull;
    if (providers != null && !providers.password) {
      if (!_redirectedToLogin) {
        _redirectedToLogin = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _goToLogin();
        });
      }
      return const Scaffold(body: SizedBox.shrink());
    }
    final l10n = AppLocalizations.of(context)!;

    return AuthPage(
      title:
          _awaitingVerification ? l10n.authVerifyTitle : l10n.authSignupHeading,
      child: providers == null
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: MitlistSpacing.xl),
              child: Center(child: AppSpinner.page()),
            )
          : _buildSignUpMethods(l10n, providers),
    );
  }

  /// OAuth first, the registration form last. A server with providers turned
  /// on leads with them and folds the form behind a button; a self-host with
  /// nothing but passwords shows the form straight away.
  Widget _buildSignUpMethods(
    AppLocalizations l10n,
    OAuthProviderAvailability providers,
  ) {
    // A server that takes no new accounts, or only invited ones, says so
    // here instead of failing after the form is filled in.
    final invite = inviteCode;
    final refusal = signupRefusal(
      providers.signup,
      hasInvite: invite != null && invite.trim().isNotEmpty,
    );
    if (refusal != null) {
      return AppEmptyState(
        paddingPreset: AppEmptyStatePadding.sm,
        title: refusal == SignupMode.closed
            ? l10n.authSignupClosedTitle
            : l10n.authSignupInviteTitle,
        description: refusal == SignupMode.closed
            ? l10n.authSignupClosedBody
            : l10n.authSignupInviteBody,
        action: AppButton(
          text: l10n.authSignupSignInLink,
          variant: AppButtonVariant.outline,
          onPressed: _goToLogin,
        ),
      );
    }
    final busy = _isLoading || _isSuccess;
    final hasOAuth = providers.google || providers.apple;
    // While no email can go out, a new form would end at a code that never
    // comes: the other ways stay, and one already being filled in.
    final emailDown = ref.watch(emailDownProvider);
    final guestDoor =
        providers.guest && (invite == null || invite.trim().isEmpty);
    final typed = _nameController.text.isNotEmpty ||
        _emailController.text.isNotEmpty ||
        _passwordController.text.isNotEmpty;
    final showForm =
        emailDown ? typed : !hasOAuth || _showEmailForm || _emailChosen;
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_errorMessage != null) ...[
          AppAlert(
            type: AppAlertType.error,
            message: _errorMessage!,
          ),
          const SizedBox(height: MitlistSpacing.space3),
        ],
        if (emailDown && !_awaitingVerification) ...[
          Semantics(
            liveRegion: true,
            child: AppAlert(
              type: AppAlertType.info,
              message: hasOAuth || guestDoor
                  ? l10n.authEmailDownOthers
                  : l10n.authEmailDown,
            ),
          ),
          const SizedBox(height: MitlistSpacing.space3),
        ],
        // Nothing but the code field once registration has been sent: the
        // provider buttons would abandon a half-finished account.
        if (!_awaitingVerification) ...[
          if (providers.google) ...[
            AppButton(
              text: l10n.authLoginGoogle,
              icon: const GoogleLogo(size: 20),
              variant: AppButtonVariant.outline,
              color: AppButtonColor.neutral,
              isLoading: oauthProvider == 'google',
              onPressed: (busy || oauthProvider != null)
                  ? null
                  : () => startOAuth('google'),
            ),
            const SizedBox(height: MitlistSpacing.space3),
          ],
          if (providers.apple) ...[
            AppButton(
              text: l10n.authLoginApple,
              icon: const AppIcon(name: 'apple', size: 20),
              variant: AppButtonVariant.outline,
              color: AppButtonColor.neutral,
              isLoading: oauthProvider == 'apple',
              onPressed: (busy || oauthProvider != null)
                  ? null
                  : () => startOAuth('apple'),
            ),
            const SizedBox(height: MitlistSpacing.space3),
          ],
          // Email is the third way in, as plain as the other two.
          if (hasOAuth && !showForm && !emailDown) ...[
            AppButton(
              text: l10n.authSignupWithEmailButton,
              icon: const Icon(Icons.mail_outline_rounded, size: 20),
              variant: AppButtonVariant.outline,
              color: AppButtonColor.neutral,
              onPressed: busy ? null : _unfoldEmailForm,
            ),
            const SizedBox(height: MitlistSpacing.space3),
          ],
          if (hasOAuth && showForm) ...[
            Divider(color: scheme.outlineVariant, thickness: 1, height: 1),
            const SizedBox(height: MitlistSpacing.space3),
          ],
        ],
        if (!_awaitingVerification) ...[
          if (showForm) ...[
            AppInput(
              label: l10n.commonName,
              hint: l10n.authSignupNameHint,
              controller: _nameController,
              focusNode: _nameFocus,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.name],
              onSubmitted: (_) => _emailFocus.requestFocus(),
              errorText: _nameError,
            ),
            const SizedBox(height: MitlistSpacing.space3),
            AppInput(
              label: l10n.authSignupEmail,
              hint: l10n.authSignupEmailHint,
              controller: _emailController,
              focusNode: _emailFocus,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              onSubmitted: (_) => _passwordFocus.requestFocus(),
              errorText: _emailError,
            ),
            const SizedBox(height: MitlistSpacing.space3),
            AppInput(
              label: l10n.authSignupPassword,
              hint: '••••••••',
              controller: _passwordController,
              focusNode: _passwordFocus,
              obscureText: true,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.newPassword],
              onSubmitted: (_) => _submit(),
              errorText: _passwordError,
            ),
            const SizedBox(height: MitlistSpacing.space2),
            PasswordStrengthBar(
              password: _passwordController.text,
            ),
            const SizedBox(height: MitlistSpacing.space2),
            PasswordRequirements(
              password: _passwordController.text,
            ),
            const SizedBox(height: MitlistSpacing.space3),
          ],
        ] else ...[
          Text(
            l10n.authVerifyBody(_emailController.text.trim()),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: MitlistSpacing.space3),
          const EmailDelayNote(),
          AppInput(
            label: l10n.authVerifyCodeLabel,
            hint: l10n.authVerifyCodeHint,
            controller: _verificationController,
            focusNode: _verificationFocus,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.oneTimeCode],
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: MitlistSpacing.space2),
          AppButton(
            text: l10n.authVerifyResend,
            variant: AppButtonVariant.ghost,
            color: AppButtonColor.primary,
            onPressed: _isLoading ? null : _resendVerification,
          ),
          AppButton(
            text: l10n.accountVerifyUseDifferentAddress,
            variant: AppButtonVariant.ghost,
            color: AppButtonColor.primary,
            onPressed: _isLoading ? null : _otherAddress,
          ),
          const SizedBox(height: MitlistSpacing.space3),
        ],
        if (showForm || _awaitingVerification)
          SizedBox(
            width: double.infinity,
            child: AppButton(
              text: _awaitingVerification
                  ? l10n.authVerifyButton
                  : l10n.authSignupCreateAccount,
              variant: AppButtonVariant.solid,
              color: AppButtonColor.primary,
              size: AppButtonSize.lg,
              isLoading: _isLoading,
              isSuccess: _isSuccess,
              onPressed: (_isLoading || _isSuccess) ? null : _submit,
            ),
          ),
        // Trying it first, without an account: a quiet line, like "Have an
        // account? Sign in", not a fourth door (an invite has its own name
        // door on the invite page).
        if (guestDoor && !_awaitingVerification) ...[
          const SizedBox(height: MitlistSpacing.space3),
          const GuestContinueButton(quiet: true),
        ],
        const SizedBox(height: MitlistSpacing.space4),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              l10n.authSignupHaveAccount,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            AppButton(
              variant: AppButtonVariant.ghost,
              color: AppButtonColor.primary,
              text: l10n.authSignupSignInLink,
              onPressed: _goToLogin,
            ),
          ],
        ),
        const SizedBox(height: MitlistSpacing.space2),
        _TermsLine(
          onTerms: () => _showLegalSheet(
            title: l10n.accountTermsTitle,
            paragraphs: [
              l10n.authSignupTermsP1,
              l10n.authSignupTermsP2,
              l10n.authSignupTermsP3,
            ],
            fullTextUrl: IapConfig.termsUrl,
          ),
          onPrivacy: () => _showLegalSheet(
            title: l10n.authSignupPrivacyPolicy,
            paragraphs: [
              l10n.authSignupPrivacyP1,
              l10n.authSignupPrivacyP2,
              l10n.authSignupPrivacyP3,
            ],
            fullTextUrl: IapConfig.privacyUrl,
          ),
        ),
      ],
    );
  }
}

/// "By creating an account, you agree to our Terms of Service and Privacy
/// Policy." as one sentence that wraps like prose, with the two names as
/// links.
class _TermsLine extends StatelessWidget {
  const _TermsLine({required this.onTerms, required this.onPrivacy});

  final VoidCallback onTerms;
  final VoidCallback onPrivacy;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final base = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
          height: 1.5,
        );
    final link = base?.copyWith(
      color: scheme.onSurface,
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.underline,
      decorationColor: scheme.onSurfaceVariant,
    );
    // A widget, not a tappable stretch of text, which Tab passes by.
    WidgetSpan opens(String name, VoidCallback onTap) => WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: AppTap(
            onTap: onTap,
            child: Text(name, style: link, textScaler: TextScaler.noScaling),
          ),
        );
    return Text.rich(
      TextSpan(
        style: base,
        children: [
          TextSpan(text: l10n.authSignupTermsPrefix),
          opens(l10n.accountTermsTitle, onTerms),
          TextSpan(text: l10n.authSignupAnd),
          opens(l10n.authSignupPrivacyPolicy, onPrivacy),
          TextSpan(text: l10n.authSignupPeriod),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}
