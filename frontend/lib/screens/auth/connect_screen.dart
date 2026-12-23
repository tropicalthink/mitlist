import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/api_config.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/auth_provider.dart';
import '../../providers/outbox_provider.dart'
    show outboxCoordinatorProvider, serverProbeProvider;
import '../../theme/spacing.dart';
import '../../utils/open_in_app.dart';
import '../../utils/server_link.dart';
import '../../widgets/alert.dart';
import '../../widgets/app_button.dart';
import '../you/account_leaving.dart';
import 'auth_page.dart';

/// Asks before the app moves to the server a link or QR code names
/// (`/connect?server=…&invite=…`). Nobody is taken to another server by a tap
/// on a link alone: the page says which one it is and what is left behind.
class ConnectScreen extends ConsumerStatefulWidget {
  const ConnectScreen({super.key, required this.link});

  final ServerLink link;

  @override
  ConsumerState<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends ConsumerState<ConnectScreen> {
  bool _busy = false;
  String? _error;

  ServerLink get _link => widget.link;

  /// The phone app talks to https only (Android and iOS block the rest).
  bool get _plainHttp {
    final uri = Uri.tryParse(_link.server ?? '');
    if (uri == null || uri.scheme != 'http') return false;
    return !(kDebugMode &&
        const {'localhost', '127.0.0.1', '10.0.2.2'}.contains(uri.host));
  }

  Future<void> _connect() async {
    final l10n = AppLocalizations.of(context)!;
    final router = GoRouter.of(context);
    // Kept past this page: signing out rebuilds what is under it.
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() {
      _busy = true;
      _error = null;
    });
    final address = _link.server ?? ApiConfig.defaultBaseUrl;
    if (!await ref.read(serverProbeProvider)(address)) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.authServerUnreachable;
      });
      return;
    }
    if (ref.read(authStateProvider) && !await _nothingLeftUnsent()) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    await switchServer(container, _link.server);
    final invite = _link.invite;
    router.go(invite == null ? '/welcome' : '/join/$invite');
  }

  /// Sends what this phone still holds for the server it leaves: the next
  /// person signing in here would wipe it. False keeps the server as it is.
  Future<bool> _nothingLeftUnsent() async {
    try {
      final outbox = await ref.read(outboxCoordinatorProvider.future);
      await outbox
          .flushSession(reason: 'switching server')
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      // What could not be sent is counted next.
    }
    if (!mounted) return false;
    return outboxLetsAccountGo(context, ref, deleting: false);
  }

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(ref.read(authStateProvider) ? '/home' : '/welcome');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final signedIn = ref.watch(authStateProvider);
    final guest = signedIn && ref.watch(isGuestProvider);
    final now = ApiConfig.isConfigured
        ? ServerLink(server: ApiConfig.runtimeBaseUrl).host
        : null;

    Widget line(String text) => Padding(
          padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
          child: Text(text, style: theme.textTheme.bodyLarge),
        );

    return AuthPage(
      title: l10n.connectTitle(_link.host),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_link.invite != null) line(l10n.connectInvite),
          if (_plainHttp)
            line(l10n.connectNeedsHttps(_link.server!))
          else ...[
            line(now == null ? l10n.connectBodyFirst : l10n.connectBody(now)),
            if (guest)
              line(l10n.connectGuest(now ?? ''))
            else if (signedIn)
              line(l10n.connectSignedIn(now ?? '')),
          ],
          if (_error != null) ...[
            AppAlert(type: AppAlertType.error, message: _error!),
            const SizedBox(height: MitlistSpacing.md),
          ],
          const SizedBox(height: MitlistSpacing.sm),
          if (!_plainHttp) ...[
            AppButton(
              text: l10n.connectButton,
              size: AppButtonSize.lg,
              isLoading: _busy,
              onPressed: _busy ? null : _connect,
            ),
            const SizedBox(height: MitlistSpacing.sm),
          ],
          AppButton(
            text: l10n.commonNotNow,
            variant: AppButtonVariant.ghost,
            color: AppButtonColor.neutral,
            onPressed: _busy ? null : _leave,
          ),
        ],
      ),
    );
  }
}

/// `/connect` on a self-hosted server's own web app: how to get this server
/// into the phone app. On a computer a QR code the phone's camera reads, on
/// the phone itself one tap.
class PhoneAppScreen extends StatelessWidget {
  const PhoneAppScreen({super.key, this.origin, this.onPhone});

  /// The server's address; the page's own by default.
  final String? origin;

  /// Whether this browser is the phone's; read from the platform by default.
  final bool? onPhone;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final address = origin ?? ApiConfig.baseUrl;
    final secure = address.startsWith('https://');
    final here = (onPhone ?? isMobileBrowser) && secure;
    return AuthPage(
      title: l10n.connectPhoneTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            here
                ? l10n.connectPhoneHere
                : secure
                    ? l10n.connectPhoneScan
                    : l10n.connectPhoneScanHttp,
            style: theme.textTheme.bodyLarge,
          ),
          const SizedBox(height: MitlistSpacing.lg),
          if (here)
            AppButton(
              text: l10n.openInAppButton,
              size: AppButtonSize.lg,
              onPressed: () => unawaited(launchUrl(
                openInAppUri(
                  inAppPath('/connect'),
                  isAndroid: isAndroidBrowser,
                  fallbackUrl: Uri.base,
                ),
                webOnlyWindowName: '_self',
              )),
            )
          else ...[
            Center(
              // White whatever the theme: a camera reads dark on light.
              child: ColoredBox(
                color: Colors.white,
                child: QrImageView(
                  data: secure ? '$address/connect' : address,
                  size: 220,
                  padding: const EdgeInsets.all(MitlistSpacing.md),
                  semanticsLabel: l10n.connectPhoneTitle,
                ),
              ),
            ),
            const SizedBox(height: MitlistSpacing.sm),
            SelectableText(
              address,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: MitlistSpacing.md),
          AppButton(
            text: l10n.connectStayInBrowser,
            variant: AppButtonVariant.ghost,
            color: AppButtonColor.neutral,
            onPressed: () =>
                context.canPop() ? context.pop() : context.go('/home'),
          ),
        ],
      ),
    );
  }
}
