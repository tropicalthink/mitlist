import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/api_config.dart';
import '../../l10n/app_localizations.dart';
import '../../models/auth_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/list_provider.dart' show appDatabaseProvider;
import '../../providers/outbox_provider.dart' show outboxCoordinatorProvider;
import '../../router.dart' show resetLastShellTab;
import '../../services/api_error_mapper.dart' show isUnknownInvite;
import '../../services/auth_service.dart';
import '../../services/prompt_budget.dart';
import '../../theme/spacing.dart';
import '../../utils/friendly_error.dart';
import '../../utils/haptics.dart';
import '../../widgets/alert.dart';
import '../../widgets/app_button.dart';
import '../../widgets/remember_me_row.dart';
import '../../widgets/spinner.dart';
import '../you/account_leaving.dart';
import 'auth_page.dart';

/// `/join/K7PM-3XQD`: someone already signed in on another device goes on as
/// themselves here (utils/handover_code.dart). The page says who that is and
/// what goes on this device, and signs in only when they say so: a link alone
/// never signs anyone in.
class HandoverScreen extends ConsumerStatefulWidget {
  const HandoverScreen({super.key, required this.code});

  final String code;

  @override
  ConsumerState<HandoverScreen> createState() => _HandoverScreenState();
}

class _HandoverScreenState extends ConsumerState<HandoverScreen> {
  HandoverView? _view;

  /// Who is signed in here now, if anyone.
  User? _here;

  /// The guest here has a list of their own that goes with them.
  bool _hasOwnList = false;
  bool _gone = false;
  bool _busy = false;
  bool _remember = true;
  String? _error;

  AppLocalizations get l10n => AppLocalizations.of(context)!;

  @override
  void initState() {
    super.initState();
    unawaited(_look());
  }

  Future<void> _look() async {
    setState(() => _error = null);
    try {
      final auth = await ref.read(authServiceProviderAsync.future);
      final signedIn = ref.read(authStateProvider);
      final view = await auth.lookAtHandover(widget.code);
      final here = signedIn ? await _who(auth) : null;
      final ownList = signedIn && await _anythingHere();
      if (!mounted) return;
      setState(() {
        _view = view;
        _here = here;
        _hasOwnList = ownList;
      });
    } catch (e) {
      _failed(e);
    }
  }

  void _failed(Object error) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _gone = isUnknownInvite(error);
      _error = _gone ? null : friendlyErrorMessage(error, l10n);
    });
  }

  Future<User?> _who(AuthService auth) async {
    try {
      return await auth.getMe();
    } catch (_) {
      return null; // offline or signed out meanwhile; the page works without
    }
  }

  Future<bool> _anythingHere() async {
    try {
      final db = ref.read(appDatabaseProvider);
      return (await (db.select(db.listItemsTable)..limit(1)).get()).isNotEmpty;
    } catch (_) {
      return true;
    }
  }

  Future<void> _goOn() async {
    final view = _view;
    if (view == null || _busy) return;
    final router = GoRouter.of(context);
    // Held past this page: signing out rebuilds what is under it.
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final auth = await container.read(authServiceProviderAsync.future);
      if (container.read(authStateProvider)) {
        // A guest's own list goes with them, sent or not.
        if (!container.read(isGuestProvider) && !await _nothingLeftUnsent()) {
          if (mounted) setState(() => _busy = false);
          return;
        }
        // Still good? Nobody signs out here for a code that is not.
        await auth.lookAtHandover(widget.code);
        await auth.logout();
        container.read(isGuestProvider.notifier).state = false;
        container.read(authStateProvider.notifier).state = false;
      }
      final pair = await auth.takeHandover(widget.code,
          rememberMe: view.isGuest || _remember);
      // They know mitlist and chose to come here: nothing is offered now.
      container.read(promptBudgetProvider).markFirstRun();
      container.read(pendingAuthNavigationProvider.notifier).state = null;
      container.read(isGuestProvider.notifier).state =
          pair.user?.isGuest ?? view.isGuest;
      container.read(authStateProvider.notifier).state = true;
      unawaited(Haptics.success());
      await resetLastShellTab();
      router.go('/home');
    } catch (e) {
      _failed(e);
    }
  }

  /// Sends what this device still holds for the account that is signed out.
  Future<bool> _nothingLeftUnsent() async {
    try {
      final outbox = await ref.read(outboxCoordinatorProvider.future);
      await outbox
          .flushSession(reason: 'going on as someone else')
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      // What could not be sent is counted next.
    }
    if (!mounted) return false;
    return outboxLetsAccountGo(context, ref, deleting: false);
  }

  void _leave() => context.canPop()
      ? context.pop()
      : context.go(ref.read(authStateProvider) ? '/home' : '/welcome');

  @override
  Widget build(BuildContext context) {
    final view = _view;
    if (_gone) {
      return AuthPage(
        title: l10n.handoverGoneTitle,
        child: _column([
          _line(l10n.handoverGoneBody(l10n.handoverTitle)),
          _away(l10n.commonClose),
        ]),
      );
    }
    if (view == null) {
      return AuthPage(
        child: _column([
          if (_error == null)
            const Center(child: AppSpinner(size: AppSpinnerSize.lg))
          else ...[
            AppAlert(type: AppAlertType.error, message: _error!),
            const SizedBox(height: MitlistSpacing.md),
            AppButton(
              text: l10n.commonRetry,
              size: AppButtonSize.lg,
              onPressed: () => unawaited(_look()),
            ),
            _away(l10n.commonNotNow),
          ],
        ]),
      );
    }
    final name = view.name;
    final here = _here;
    if (here != null && here.id == view.userId) {
      return AuthPage(
        title: l10n.handoverAlready(name),
        child: AppButton(
          text: l10n.handoverOpen,
          size: AppButtonSize.lg,
          onPressed: () => context.go('/home'),
        ),
      );
    }
    return AuthPage(
      title: name.isEmpty
          ? l10n.handoverAskTitlePlain
          : l10n.handoverAskTitle(name),
      child: _column([
        if (view.households.isNotEmpty)
          _line(l10n.handoverAskWith(view.households.join(', '))),
        if (here != null && here.isGuest && _hasOwnList)
          _line(l10n.handoverLeavesList)
        else if (here != null && !here.isGuest)
          _line(l10n.handoverLeavesAccount(
              here.firstName.isEmpty ? here.email : here.firstName)),
        if (ApiConfig.isWeb && !view.isGuest)
          RememberMeRow(
            value: _remember,
            onChanged: _busy ? null : (v) => setState(() => _remember = v),
          ),
        if (_error != null) ...[
          AppAlert(type: AppAlertType.error, message: _error!),
          const SizedBox(height: MitlistSpacing.md),
        ],
        const SizedBox(height: MitlistSpacing.sm),
        AppButton(
          key: const ValueKey('handover-go-on'),
          text: name.isEmpty
              ? l10n.handoverAskButtonPlain
              : l10n.handoverAskButton(name),
          size: AppButtonSize.lg,
          isLoading: _busy,
          onPressed: _busy ? null : _goOn,
        ),
        _away(l10n.commonNotNow),
        if (name.isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.md),
          Text(
            l10n.handoverNotYours(name),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ],
      ]),
    );
  }

  Widget _column(List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );

  Widget _line(String text) => Padding(
        padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
        child: Text(text, style: Theme.of(context).textTheme.bodyLarge),
      );

  Widget _away(String text) => Padding(
        padding: const EdgeInsets.only(top: MitlistSpacing.sm),
        child: AppButton(
          text: text,
          variant: AppButtonVariant.ghost,
          color: AppButtonColor.neutral,
          onPressed: _busy ? null : _leave,
        ),
      );
}
