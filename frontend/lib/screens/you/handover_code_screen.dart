import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/api_config.dart';
import '../../l10n/app_localizations.dart';
import '../../models/auth_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../utils/friendly_error.dart';
import '../../utils/invite_link.dart';
import '../../utils/open_in_app.dart';
import '../../utils/server_link.dart';
import '../../widgets/alert.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/scan_code.dart';
import '../../widgets/spinner.dart';

/// Where this page is read, which decides what it shows first.
enum HandoverFrom { phoneBrowser, computerBrowser, app }

/// "mitlist on another device": a code that lets this person go on as
/// themselves in the app or in another browser, once (HandoverScreen is the
/// other side). In a phone's browser the app is one tap away; a computer
/// shows the code to scan; the app says how to type it at a computer.
class HandoverCodeScreen extends ConsumerStatefulWidget {
  const HandoverCodeScreen({super.key, this.from});

  /// Read from the platform by default.
  final HandoverFrom? from;

  @override
  ConsumerState<HandoverCodeScreen> createState() => _HandoverCodeScreenState();
}

class _HandoverCodeScreenState extends ConsumerState<HandoverCodeScreen>
    with WidgetsBindingObserver {
  static const _askEvery = Duration(seconds: 3);

  User? _me;
  ({String code, DateTime until})? _code;
  bool _taken = false;
  bool _signingOut = false;
  String? _error;
  Timer? _ticking;
  bool _asking = false;

  AppLocalizations get l10n => AppLocalizations.of(context)!;

  HandoverFrom get _from =>
      widget.from ??
      // The app takes no server without https, so there it is the browsers.
      (isMobileBrowser && Uri.base.isScheme('https')
          ? HandoverFrom.phoneBrowser
          : ApiConfig.isWeb && !isMobileBrowser
              ? HandoverFrom.computerBrowser
              : HandoverFrom.app);

  /// A guest nobody named goes by both words it was given.
  String get _name => switch (_me) {
        final me? => me.hasName ? me.firstName : me.fullName,
        null => '',
      };

  bool get _ranOut {
    final code = _code;
    return code != null && !DateTime.now().isBefore(code.until);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_open());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticking?.cancel();
    super.dispose();
  }

  /// Back from the store, the button must still work.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _ticking?.cancel();
      return;
    }
    final code = _code;
    if (code == null || _taken) return;
    if (code.until.difference(DateTime.now()) < const Duration(minutes: 2)) {
      unawaited(_open());
    } else {
      _watch();
    }
  }

  Future<void> _open() async {
    _ticking?.cancel();
    setState(() {
      _error = null;
      _code = null;
      _taken = false;
    });
    try {
      final auth = await ref.read(authServiceProviderAsync.future);
      final me = auth.cachedMe ?? await auth.getMe();
      final code = await auth.openHandover();
      if (!mounted) return;
      setState(() {
        _me = me;
        _code = code;
      });
      _watch();
    } catch (e) {
      if (mounted) setState(() => _error = friendlyErrorMessage(e, l10n));
    }
  }

  /// Until the code is used or runs out, whichever comes first.
  void _watch() {
    _ticking?.cancel();
    _ticking = Timer.periodic(_askEvery, (_) => unawaited(_ask()));
  }

  Future<void> _ask() async {
    final code = _code;
    if (code == null || _asking) return;
    if (_ranOut) {
      _ticking?.cancel();
      setState(() {});
      return;
    }
    _asking = true;
    try {
      final auth = await ref.read(authServiceProviderAsync.future);
      final taken = await auth.handoverTaken(code.code);
      if (!mounted || !taken || _code != code) return;
      _ticking?.cancel();
      setState(() => _taken = true);
    } catch (_) {
      // Asked again in a moment; the code works all the same.
    } finally {
      _asking = false;
    }
  }

  Future<void> _signOutOthers() async {
    final sure = await showAppDialog<bool>(
      context: context,
      title: l10n.signOutOthers,
      body: Text(_me?.isGuest == true
          ? '${l10n.signOutOthersBody} ${l10n.signOutOthersGuest}'
          : l10n.signOutOthersBody),
      actions: [
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.outline,
          color: AppButtonColor.neutral,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
        ),
        AppButton(
          text: l10n.signOutOthers,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    if (sure != true || !mounted) return;
    setState(() => _signingOut = true);
    try {
      final AuthService auth = await ref.read(authServiceProviderAsync.future);
      await auth.signOutOthers();
      if (!mounted) return;
      AppToast.success(context, l10n.signOutOthersDone);
      // The code on this page ended with the rest.
      unawaited(_open());
    } catch (e) {
      if (mounted) AppToast.error(context, friendlyErrorMessage(e, l10n));
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  void _openApp(String code) => unawaited(launchUrl(
        openInAppUri(
          inAppPath('/join/$code'),
          isAndroid: isAndroidBrowser,
          fallbackUrl: Uri.parse(playStoreUrl),
        ),
        webOnlyWindowName: '_self',
      ));

  void _getApp() => unawaited(launchUrl(
        getTheAppUri(
          isAndroid: isAndroidBrowser,
          language: Localizations.localeOf(context).languageCode,
        ),
      ));

  @override
  Widget build(BuildContext context) {
    final code = _code;
    final error = _error;
    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.handoverPageTitle,
        showStandardActions: false,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(MitlistSpacing.md),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AnimatedSize(
                    duration: MitlistAnimations.resolve(
                        context, MitlistAnimations.medium),
                    alignment: Alignment.topCenter,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (error != null) ...[
                          AppAlert(type: AppAlertType.error, message: error),
                          const SizedBox(height: MitlistSpacing.md),
                          _again(l10n.commonRetry),
                        ] else if (code == null)
                          const SizedBox(
                            height: 280,
                            child: Center(child: AppSpinner.page()),
                          )
                        else if (_taken)
                          ..._used()
                        else if (_ranOut) ...[
                          Semantics(
                            liveRegion: true,
                            child: _text(l10n.handoverRanOut),
                          ),
                          _again(l10n.handoverNewCode),
                        ] else
                          ..._ways(code),
                      ],
                    ),
                  ),
                  const SizedBox(height: MitlistSpacing.xl),
                  AppButton(
                    text: l10n.signOutOthers,
                    variant: AppButtonVariant.ghost,
                    color: AppButtonColor.neutral,
                    isLoading: _signingOut,
                    onPressed: _signingOut ? null : _signOutOthers,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _used() => [
        Semantics(
          liveRegion: true,
          child: Text(
            l10n.handoverTaken(_name),
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        const SizedBox(height: MitlistSpacing.sm),
        _text(l10n.handoverNotYou(l10n.signOutOthers)),
      ];

  List<Widget> _ways(({String code, DateTime until}) code) {
    return [
      ...switch (_from) {
        HandoverFrom.phoneBrowser => [
            _text(l10n.handoverIntroPhoneBrowser(_name)),
            AppButton(
              text: l10n.handoverGetApp,
              variant: AppButtonVariant.outline,
              color: AppButtonColor.neutral,
              size: AppButtonSize.lg,
              onPressed: _getApp,
            ),
            const SizedBox(height: MitlistSpacing.sm),
            AppButton(
              key: const ValueKey('handover-open-app'),
              text: l10n.handoverOpenApp(_name),
              size: AppButtonSize.lg,
              onPressed: () => _openApp(code.code),
            ),
            const SizedBox(height: MitlistSpacing.lg),
            _text(l10n.handoverTypeCode(
                l10n.coldStartSignIn, l10n.handoverUseCode)),
            _big(code.code),
          ],
        HandoverFrom.computerBrowser => [
            _text(l10n.handoverIntroScan(_name)),
            _scan(code.code),
            const SizedBox(height: MitlistSpacing.lg),
            _text(l10n.handoverTypeCode(
                l10n.coldStartSignIn, l10n.handoverUseCode)),
            _big(code.code),
          ],
        HandoverFrom.app => [
            _text(l10n.handoverIntroApp(
              Uri.parse(_base).authority,
              l10n.coldStartSignIn,
              l10n.handoverUseCode,
            )),
            _big(code.code),
            const SizedBox(height: MitlistSpacing.lg),
            _text(l10n.handoverOtherPhone),
            _scan(code.code),
          ],
      },
      const SizedBox(height: MitlistSpacing.lg),
      Text(
        l10n.handoverOnce(MaterialLocalizations.of(context).formatTimeOfDay(
          TimeOfDay.fromDateTime(code.until.toLocal()),
          alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
        )),
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
      ),
    ];
  }

  String get _base =>
      ref.watch(inviteLinkBaseProvider).valueOrNull ?? inviteLinkBase();

  Widget _text(String text) => Padding(
        padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
        child: Text(text, style: Theme.of(context).textTheme.bodyLarge),
      );

  Widget _again(String text) => AppButton(
        text: text,
        size: AppButtonSize.lg,
        onPressed: () => unawaited(_open()),
      );

  Widget _scan(String code) => Center(
        child: ScanCode(
          data: buildWebInviteLink(code, base: _base),
          size: 240,
          padding: MitlistSpacing.md,
          semanticsLabel: l10n.handoverTitle,
        ),
      );

  Widget _big(String code) => Semantics(
        label: code.split('').join(' '),
        excludeSemantics: true,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            code,
            key: const ValueKey('handover-code'),
            maxLines: 1,
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2,
                ),
          ),
        ),
      );
}
