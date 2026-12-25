import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/pending_oauth.dart';
import '../../providers/auth_provider.dart';
import '../../services/api_error_mapper.dart';
import '../../services/auth_service.dart';
import '../../theme/spacing.dart';
import '../../widgets/alert.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../utils/friendly_error.dart';
import '../../l10n/app_localizations.dart';
import 'auth_error_messages.dart';
import '../../widgets/spinner.dart';

class OAuthCallbackScreen extends ConsumerStatefulWidget {
  const OAuthCallbackScreen({
    super.key,
    required this.uri,
  });

  final Uri uri;

  @override
  ConsumerState<OAuthCallbackScreen> createState() =>
      _OAuthCallbackScreenState();
}

class _OAuthCallbackScreenState extends ConsumerState<OAuthCallbackScreen> {
  String? _error;

  /// The exchange never reached the server (offline, a dropped connection),
  /// so the one-time code is still good and trying again is honest.
  bool _canRetry = false;

  /// The round-trip this device started, and whether this callback is its
  /// own: it carries back that round-trip's app state, rather than being a
  /// finished one replayed or someone else's callback link. Read once, with
  /// the parked destination, so a retry still finds them.
  PendingOAuth? _pending;
  bool _own = false;
  bool _pendingRead = false;
  String? _parkedNavigation;

  /// True when this round-trip upgrades the signed-in guest rather than
  /// signing someone in. The person belongs back on their account page, not
  /// in onboarding.
  bool get _isLink => _own && _pending!.link;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _complete());
  }

  Future<void> _complete() async {
    final l10n = AppLocalizations.of(context)!;
    final params = _callbackParams(widget.uri);
    final provider = params['provider'];
    final code = params['code'];
    final state = params['state'];
    final idToken = params['id_token'];
    final accessToken = params['access_token'];
    final refreshToken = params['refresh_token'];
    final handoff = params['handoff'];
    final oauthError = params['error'];
    final hasHandoff = handoff != null && handoff.isNotEmpty;

    AuthService? service;
    try {
      final authService = await ref.read(authServiceProviderAsync.future);
      service = authService;
      if (!_pendingRead) {
        _pending = authService.pendingOAuth;
        _own = _pending?.isFinishedBy(params['app_state']) ?? false;
        _parkedNavigation = await authService.consumePendingOAuthNavigation();
        _pendingRead = true;
      }
      final pending = _pending;
      final parkedNavigation = _parkedNavigation;

      if (oauthError != null && oauthError.isNotEmpty) {
        if (_own) await authService.clearPendingOAuth();
        if (!mounted) return;
        setState(() => _error = oauthErrorMessage(oauthError, provider, l10n));
        return;
      }
      // A handoff signs in whoever cashes it in, so only this device's own is
      // taken. A provider code needs no such check: the server only accepts
      // it from the browser holding the state cookie of the round-trip.
      final missing = accessToken != null ||
          refreshToken != null ||
          (hasHandoff
              ? !_own
              : provider == null || code == null || state == null);
      if (missing) {
        if (!mounted) return;
        setState(() => _error = l10n.oauthMissingParams);
        return;
      }

      if (hasHandoff && _isLink) {
        await authService.completeOAuthLink(handoff);
      } else if (hasHandoff) {
        await authService.exchangeOAuthHandoff(
          handoff,
          rememberMe: pending!.rememberMe,
        );
      } else {
        final redirectUri = Uri(
          scheme: Uri.base.scheme,
          host: Uri.base.host,
          port: Uri.base.hasPort ? Uri.base.port : null,
          path: '/auth/callback',
          queryParameters: {'provider': provider},
        ).toString();
        await authService.completeOAuthCallback(
          provider: provider!,
          code: code!,
          redirectUri: redirectUri,
          state: state!,
          idToken: idToken,
          rememberMe: pending?.rememberMe ?? true,
        );
      }
      // Finished: a replay of this callback is no longer this device's own.
      // Cleared before auth state flips, so the router lets it go.
      await authService.clearPendingOAuth();
      if (_isLink) {
        // The link completion saved the upgraded account's tokens. Auth state
        // is unchanged (a guest was signed in all along), so navigate by hand.
        ref.read(isGuestProvider.notifier).state = false;
        if (!mounted) return;
        AppToast.success(context, l10n.accountCreatedWelcome);
        context.go('/you');
        return;
      }
      // Preserve a destination set before the OAuth round-trip (e.g. an invite
      // accept set '/join/<code>'). In memory when the app survived the trip,
      // otherwise the copy parked in preferences; onboarding only when neither.
      if (ref.read(pendingAuthNavigationProvider) == null) {
        ref.read(pendingAuthNavigationProvider.notifier).state =
            _isLocalPath(parkedNavigation) ? parkedNavigation : '/onboarding';
      }
      ref.read(authStateProvider.notifier).state = true;
    } catch (e) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      final server = e is ApiException ? e.serverMessage : null;
      final message = (server == null
              ? null
              : oauthConflictMessage(server, provider, l10n)) ??
          friendlyErrorMessage(e, l10n);
      final canRetry = message == l10n.commonCheckConnection;
      // Only a retry still needs the round-trip; any other failure ends it.
      if (!canRetry) await service?.clearPendingOAuth();
      if (!mounted) return;
      setState(() {
        _error = message;
        _canRetry = canRetry;
      });
    }
  }

  void _retry() {
    setState(() {
      _error = null;
      _canRetry = false;
    });
    _complete();
  }

  /// Only an in-app path may be restored from storage; anything else falls
  /// back to onboarding rather than navigating somewhere unexpected.
  static bool _isLocalPath(String? path) =>
      path != null && path.startsWith('/') && !path.startsWith('//');

  /// Merges query params with URL fragment params. The backend used to put
  /// mobile tokens in the fragment; Android deep links only surface queries.
  Map<String, String> _callbackParams(Uri uri) {
    final params = Map<String, String>.from(uri.queryParameters);
    if (params.containsKey('handoff') ||
        params.containsKey('access_token') ||
        params.containsKey('code') ||
        params.containsKey('error')) {
      return params;
    }
    if (uri.fragment.isNotEmpty) {
      params.addAll(Uri.splitQueryString(uri.fragment));
    }
    return params;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.oauthSigningYouIn,
        showStandardActions: false,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(MitlistSpacing.md),
          child: _error == null
              ? const AppSpinner.page()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppAlert(type: AppAlertType.error, message: _error!),
                    if (_canRetry) ...[
                      const SizedBox(height: MitlistSpacing.md),
                      AppButton(
                        text: l10n.commonRetry,
                        onPressed: _retry,
                      ),
                    ],
                    if (!_isLink) ...[
                      // Otherwise a failed sign-in is a dead end: this screen
                      // has no other way out, and back may leave the app.
                      const SizedBox(height: MitlistSpacing.md),
                      AppButton(
                        text: l10n.commonBack,
                        variant: AppButtonVariant.outline,
                        color: AppButtonColor.neutral,
                        onPressed: () => context.go('/welcome'),
                      ),
                    ],
                    if (_isLink) ...[
                      const SizedBox(height: MitlistSpacing.md),
                      AppButton(
                        text: l10n.oauthBackToAccount,
                        variant: AppButtonVariant.outline,
                        color: AppButtonColor.neutral,
                        onPressed: () => context.go('/you'),
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}
