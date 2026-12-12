import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/api_config.dart';
import '../../config/feedback_config.dart';
import '../../models/auth_models.dart';
import '../../models/group_models.dart';
import '../../providers/app_areas_provider.dart';
import '../../sheets/app_areas_sheet.dart';
import '../../providers/auth_provider.dart'
    show authServiceProviderAsync, authStateProvider, isGuestProvider;
import '../../providers/group_provider.dart';
import '../../providers/home_widgets_provider.dart' show widgetBridgeProvider;
import '../../providers/oauth_provider.dart';
import '../../providers/onboarding_provider.dart';
import '../../providers/theme_provider.dart';
import '../../providers/text_settings_provider.dart';
import '../../providers/locale_provider.dart';
import '../../providers/list_provider.dart' show appDatabaseProvider;
import '../../providers/account_provider.dart';
import '../../providers/outbox_provider.dart' show connectivityServiceProvider;
import '../../sheets/failed_changes_sheet.dart';
import '../../repositories/account_repository.dart';
import '../../providers/finance_provider.dart';
import '../../providers/calendar_provider.dart';
import '../../router.dart' show currentGroupIdProvider;
import '../../services/api_error_mapper.dart' show ApiException;
import '../../services/auth_service.dart'
    show AuthService, DataExportUnsupported;
import '../../services/pending_guest_conversion.dart';
import '../../services/product_events.dart';
import '../../services/scan/ocr_training_data_service.dart';
import '../../providers/billing_provider.dart';
import '../../config/iap_config.dart';
import '../../sheets/accent_picker_sheet.dart';
import 'delete_account_body.dart';
import '../../sheets/email_verification_sheet.dart';
import '../../sheets/feedback_sheet.dart';
import '../../sheets/group_settings_sheet.dart';
import '../../sheets/supporter_sheet.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../widgets/alert.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_button.dart';
import '../../widgets/google_logo.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_input.dart';
import '../../utils/calendar_export_window.dart';
import '../../utils/email_address.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/supporter_badge.dart';
import '../../l10n/app_localizations.dart';
import '../../utils/friendly_error.dart';
import '../../utils/oauth_flow.dart';
import '../../utils/active_group_context.dart';

import '../../widgets/app_toast.dart';
import '../../utils/password_policy.dart';
import '../../services/app_version.dart';
import '../../utils/hub_helpers.dart' show avatarInitials;

class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key});

  @override
  ConsumerState<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends ConsumerState<AccountScreen> {
  final OcrTrainingDataService _ocrTrainingData = OcrTrainingDataService();
  bool _isLoading = true;
  bool _isSaving = false;
  String? _error;

  String _name = '';
  String _email = '';
  String? _userId;
  bool _isGuest = false;
  final _guestUpgradeKey = GlobalKey();

  /// A guest's email upgrade still waiting for its code, or null.
  PendingGuestConversion? _pendingConversion;

  /// False for an account a Google or Apple sign-in made: no password to
  /// change.
  bool _hasPassword = true;

  /// Provider whose upgrade round-trip is in flight, or null.
  String? _linkingProvider;
  bool _isEditingName = false;
  bool _isExporting = false;
  bool _ocrTrainingEnabled = false;
  bool _isOcrTrainingBusy = false;

  /// Whether the Data card shows its developer-facing rows (OCR training).
  bool _showAdvanced = false;

  /// Account-level opt-out for the post-sign-up tips emails.
  bool _tipsEmailsEnabled = true;
  bool _isTipsEmailsBusy = false;
  int _ocrTrainingSamples = 0;
  List<Group> _households = [];

  /// The household this screen's actions apply to — exports, the danger zone,
  /// and the tick in the household card.
  ///
  /// Derived from [currentGroupIdProvider] rather than stored, because a copy
  /// captured at load time goes stale the moment the group is switched from
  /// anywhere else (the hub, the groups list, a deep link).
  String? get _activeHouseholdId =>
      resolveActiveGroupId(_households, ref.read(currentGroupIdProvider));

  late final TextEditingController _nameController;
  late final FocusNode _nameFocusNode;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _nameFocusNode = FocusNode();
    _nameFocusNode.addListener(_onNameFocusChange);
    _loadData();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _settleCheckoutReturn());
  }

  /// Polar sends the buyer back to `/you?customer_session_token=…` after a
  /// purchase. The token is for Polar's own customer portal and means nothing
  /// here, so drop it from the address bar and refetch billing, which is what
  /// turns "Become a supporter" into the thank-you as soon as the webhook has
  /// landed.
  void _settleCheckoutReturn() {
    if (!mounted) return;
    // Widget tests mount this screen without a router.
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    final uri = router.routerDelegate.currentConfiguration.uri;
    if (!uri.queryParameters.containsKey('customer_session_token')) return;
    invalidateBilling(ref);
    router.replace(uri.path);
  }

  @override
  void dispose() {
    _nameFocusNode.removeListener(_onNameFocusChange);
    _nameController.dispose();
    _nameFocusNode.dispose();
    super.dispose();
  }

  void _onNameFocusChange() {
    if (!_nameFocusNode.hasFocus && _isEditingName) {
      _saveName();
    }
  }

  Future<void> _loadData() async {
    User? user;
    List<Group> households = [];

    // The saved profile paints the screen offline; the network copy replaces
    // it when it lands. Only a device that has never saved a profile has to
    // wait on (and can fail on) the request.
    final authService = await ref.read(authServiceProviderAsync.future);
    final cached = authService.cachedMe;
    if (cached != null) {
      user = cached;
      unawaited(_refreshProfile(authService));
    } else {
      try {
        user = await authService.getMe();
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _error = AppLocalizations.of(context)!.accountFailedLoadProfile;
        });
        return;
      }
    }

    try {
      households = await ref.read(cachedGroupsProvider.future);
    } catch (_) {
      // Households are optional for this screen.
    }
    // Log out can be tapped before the households arrive.
    if (!mounted) return;

    // Make sure the active group has been hydrated from SharedPreferences
    // before anything reads it, or the first build falls back to households
    // .first and shows the wrong household as selected.
    await ref.read(currentGroupIdProvider.notifier).ensureLoaded();

    var ocrTrainingEnabled = false;
    var ocrTrainingSamples = 0;
    try {
      ocrTrainingEnabled = await _ocrTrainingData.isEnabled(user.id);
      ocrTrainingSamples = await _ocrTrainingData.sampleCount(user.id);
    } catch (_) {
      // Local training collection is optional and must not block the profile.
    }

    final pendingConversion = user.isGuest
        ? PendingGuestConversion.read(
            await SharedPreferences.getInstance(), user.id)
        : null;

    if (!mounted) return;
    setState(() {
      _name = user!.fullName;
      _email = user.email;
      _userId = user.id;
      _isGuest = user.isGuest;
      _pendingConversion = pendingConversion;
      _hasPassword = user.hasPassword;
      _tipsEmailsEnabled = user.tipsEmailsEnabled;
      _households = households;
      _isLoading = false;
      _error = null;
      _ocrTrainingEnabled = ocrTrainingEnabled;
      _ocrTrainingSamples = ocrTrainingSamples;
    });
  }

  /// Background refresh behind a cache-first load. Failures are silent: the
  /// screen already shows the saved profile, and the next open retries.
  Future<void> _refreshProfile(AuthService authService) async {
    User fresh;
    try {
      fresh = await authService.getMe();
      // A rename or tips toggle still queued offline is newer than any
      // answer the server (or its offline copy) can give.
      final account = await ref.read(accountRepositoryProvider.future);
      fresh = await account.withPendingProfile(fresh);
    } catch (_) {
      return;
    }
    if (!mounted || _isEditingName) return;
    setState(() {
      _name = fresh.fullName;
      _email = fresh.email;
      _userId = fresh.id;
      _isGuest = fresh.isGuest;
      _hasPassword = fresh.hasPassword;
      _tipsEmailsEnabled = fresh.tipsEmailsEnabled;
    });
  }

  void _startEditingName() {
    setState(() {
      _isEditingName = true;
      _nameController.text = _name;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _nameFocusNode.requestFocus();
    });
  }

  Future<void> _saveName() async {
    if (_isSaving) return;
    _isSaving = true;
    if (!_isEditingName) {
      _isSaving = false;
      return;
    }
    final newName = _nameController.text.trim();
    setState(() => _isEditingName = false);
    if (newName.isEmpty) {
      _isSaving = false;
      return;
    }
    final l10n2 = AppLocalizations.of(context)!;
    try {
      // Queued offline-first: the new name shows at once (and in the saved
      // profile other screens paint from), and the outbox delivers it.
      final account = await ref.read(accountRepositoryProvider.future);
      await account.queueProfileUpdate(
          firstName: newName.split(' ')[0],
          lastName: newName.contains(' ')
              ? newName.split(' ').sublist(1).join(' ')
              : '');
      if (mounted) setState(() => _name = newName);
    } catch (e) {
      if (mounted) setState(() => _error = l10n2.accountFailedSaveName);
    } finally {
      _isSaving = false;
    }
  }

  void _showPasswordSheet() {
    final l10n = AppLocalizations.of(context)!;
    final currentPasswordController = TextEditingController();
    final newPasswordController = TextEditingController();
    final confirmPasswordController = TextEditingController();
    var isSaving = false;
    String? error;

    showAppBottomSheet(
      context: context,
      title: l10n.accountChangePassword,
      body: StatefulBuilder(
        builder: (context, setSheetState) {
          Future<void> submit() async {
            final currentPassword = currentPasswordController.text;
            final newPassword = newPasswordController.text;
            final confirmPassword = confirmPasswordController.text;

            if (currentPassword.isEmpty ||
                newPassword.isEmpty ||
                confirmPassword.isEmpty) {
              setSheetState(() => error = l10n.accountFillPasswordFields);
              return;
            }
            if (!PasswordPolicy.isSatisfied(newPassword)) {
              setSheetState(() => error = l10n.accountPasswordMinLength);
              return;
            }
            if (PasswordPolicy.isTooLong(newPassword)) {
              setSheetState(() => error = l10n.authPasswordTooLong);
              return;
            }
            if (newPassword != confirmPassword) {
              setSheetState(() => error = l10n.accountPasswordsMismatch);
              return;
            }

            setSheetState(() {
              isSaving = true;
              error = null;
            });

            try {
              final authService =
                  await ref.read(authServiceProviderAsync.future);
              await authService.changePassword(
                ChangePasswordRequest(
                  oldPassword: currentPassword,
                  newPassword: newPassword,
                ),
              );
              if (!mounted || !context.mounted) return;
              Navigator.of(context).pop();
              AppToast.success(this.context, l10n.accountPasswordChanged);
            } catch (e) {
              setSheetState(() {
                isSaving = false;
                error = friendlyErrorMessage(e, AppLocalizations.of(context)!);
              });
            }
          }

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (error != null) ...[
                AppAlert(type: AppAlertType.error, message: error!),
                const SizedBox(height: MitlistSpacing.md),
              ],
              AppInput(
                controller: currentPasswordController,
                obscureText: true,
                label: l10n.accountCurrentPassword,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: MitlistSpacing.md),
              AppInput(
                controller: newPasswordController,
                obscureText: true,
                label: l10n.accountNewPassword,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: MitlistSpacing.md),
              AppInput(
                controller: confirmPasswordController,
                obscureText: true,
                label: l10n.accountConfirmPassword,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => submit(),
              ),
              const SizedBox(height: MitlistSpacing.lg),
              AppButton(
                text: isSaving
                    ? l10n.commonSaving
                    : l10n.accountChangePasswordButton,
                onPressed: isSaving ? null : submit,
              ),
            ],
          );
        },
      ),
    );
  }

  void _showTermsSheet() {
    final l10n = AppLocalizations.of(context)!;
    showAppBottomSheet(
      context: context,
      title: l10n.accountTermsTitle,
      body: Builder(
        builder: (context) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.accountTermsBody,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: MitlistSpacing.md),
            AppButton(
              variant: AppButtonVariant.ghost,
              color: AppButtonColor.neutral,
              text: l10n.legalReadFullText,
              onPressed: () => _openLegalUrl(IapConfig.termsUrl),
            ),
          ],
        ),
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

  /// Whether leaving the account (Log out, Delete account) may go ahead with
  /// what is in the outbox. The account's own queued changes do not count:
  /// they go with the session. A change still on its way holds it until it
  /// syncs; one the server refused for good never will, so the person is
  /// told and chooses between reviewing it and losing it.
  Future<bool> _outboxLetsAccountGo({required bool deleting}) async {
    final counts = await ref
        .read(appDatabaseProvider)
        .outboxCountsExcept(AccountRepository.opTypes);
    if (!mounted) return false;
    final l10n = AppLocalizations.of(context)!;
    if (counts.pending > 0) {
      AppToast.info(
        context,
        deleting ? l10n.accountDeleteNeedsSync : l10n.accountLogoutNeedsSync,
      );
      return false;
    }
    if (counts.failed == 0) return true;
    final goAnyway = await showAppDialog<bool>(
      context: context,
      title: l10n.accountFailedChangesTitle(counts.failed),
      body: Text(deleting
          ? l10n.accountDeleteFailedChangesBody
          : l10n.accountLogoutFailedChangesBody),
      actions: [
        AppButton(
          text: l10n.accountReviewFailedChanges,
          variant: AppButtonVariant.outline,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        const SizedBox(width: MitlistSpacing.sm),
        AppButton(
          text: deleting ? l10n.accountDeleteAnyway : l10n.accountLogOutAnyway,
          color: AppButtonColor.error,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    if (goAnyway == false && mounted) {
      unawaited(showFailedChangesSheet(context));
    }
    return goAnyway == true;
  }

  /// The account's own queued changes (UI language, profile, inbox,
  /// notification preferences) need this session, so they are sent now or
  /// never: what does not go out within a few seconds is dropped, so it
  /// never lands on whoever signs in next.
  Future<void> _sendAccountChanges() async {
    try {
      if (!ref.read(connectivityServiceProvider).isKnownOffline) {
        final repo = await ref.read(accountRepositoryProvider.future);
        await repo.drainOutboxOnce().timeout(const Duration(seconds: 5));
      }
    } catch (_) {}
    await AccountRepository.discardQueued(ref.read(appDatabaseProvider));
  }

  /// Nobody can sign back into a guest account, so Log out says so first and
  /// offers to make the account real instead. True when the guest logs out
  /// anyway.
  Future<bool> _guestLogsOutAnyway() async {
    final l10n = AppLocalizations.of(context)!;
    final logOut = await showAppDialog<bool>(
      context: context,
      title: l10n.accountGuestLogoutTitle,
      body: Text(l10n.accountGuestLogoutBody),
      actions: [
        AppButton(
          text: l10n.accountCreateAccount,
          variant: AppButtonVariant.outline,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        const SizedBox(width: MitlistSpacing.sm),
        AppButton(
          text: l10n.accountLogOutAnyway,
          color: AppButtonColor.error,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    if (logOut == false && mounted) unawaited(_createAccountInstead());
    return logOut == true;
  }

  /// The email upgrade where the server takes it, else the guest card with
  /// whatever sign-in it offers.
  Future<void> _createAccountInstead() async {
    final password =
        ref.read(oauthProvidersProvider).valueOrNull?.password ?? true;
    if (password && _pendingConversion == null) {
      return _showConvertGuestSheet();
    }
    final card = _guestUpgradeKey.currentContext;
    if (card != null) await Scrollable.ensureVisible(card);
  }

  Future<void> _onLogout() async {
    if (_isSaving) return;
    if (_isGuest && !await _guestLogsOutAnyway()) return;
    _isSaving = true;
    try {
      if (!await _outboxLetsAccountGo(deleting: false)) {
        _isSaving = false;
        return;
      }
      await _sendAccountChanges();
      if (_userId != null) await _ocrTrainingData.clear(_userId!);
    } catch (_) {}
    try {
      final authService = await ref.read(authServiceProviderAsync.future);
      await authService.logout();
    } catch (_) {}
    // logout() clears the tokens even when its network cleanup fails, so the
    // auth state must flip regardless of what the wipe below does — otherwise
    // a throw leaves a tokenless session the router still treats as signed in
    // and bounces straight back into the app.
    ref.read(authStateProvider.notifier).state = false;
    try {
      await ref.read(appDatabaseProvider).clearAllUserData();
    } catch (_) {}
    unawaited(ref.read(currentGroupIdProvider.notifier).set(null));
    ref.invalidate(cachedGroupsProvider);
    ref.invalidate(hubQuickStartPrefsProvider);
    if (mounted) context.goNamed('welcome');
    _isSaving = false;
  }

  Future<void> _confirmDeleteAccount() async {
    if (_isSaving) return;
    _isSaving = true;
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: l10n.accountDeleteAccount,
      body: DeleteAccountBody(
        subscription: ref.read(billingStatusProvider).valueOrNull?.subscription,
      ),
      actions: [
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.outline,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        const SizedBox(width: MitlistSpacing.sm),
        AppButton(
          text: l10n.commonDelete,
          color: AppButtonColor.error,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    if (confirmed != true || !mounted) {
      _isSaving = false;
      return;
    }
    try {
      if (!await _outboxLetsAccountGo(deleting: true)) {
        _isSaving = false;
        return;
      }
      if (_userId != null) await _ocrTrainingData.clear(_userId!);
    } catch (_) {}
    try {
      final authService = await ref.read(authServiceProviderAsync.future);
      await authService.deleteMe();
      // The account is gone, and its queued changes with it.
      await AccountRepository.discardQueued(ref.read(appDatabaseProvider));
      await ref.read(appDatabaseProvider).clearAllUserData();
      ref.read(authStateProvider.notifier).state = false;
      unawaited(ref.read(currentGroupIdProvider.notifier).set(null));
      ref.invalidate(cachedGroupsProvider);
      ref.invalidate(hubQuickStartPrefsProvider);
      if (!mounted) return;
      context.goNamed('welcome');
    } catch (e) {
      if (!mounted) return;
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    } finally {
      _isSaving = false;
    }
  }

  Widget _buildSkeletonProfileCard() {
    return AppCard(
      child: Row(
        children: [
          const AppSkeleton(
            width: MitlistSpacing.space12,
            height: MitlistSpacing.space12,
            borderRadius: AppSkeletonRadius.sm,
          ),
          const SizedBox(width: MitlistSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppSkeleton(width: 200, height: 24),
                const SizedBox(height: MitlistSpacing.sm),
                AppSkeleton(width: 160, height: 14),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileCard() {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;

    return AppCard(
      child: Row(
        children: [
          // Initials, as everywhere else a person appears (activity,
          // members); the generic glyph only while there is no name yet.
          ExcludeSemantics(
            child: Container(
              width: MitlistSpacing.space12,
              height: MitlistSpacing.space12,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              padding: const EdgeInsets.all(MitlistSpacing.sm),
              child: _name.trim().isEmpty
                  ? AppIcon(
                      name: 'userCircle',
                      size: MitlistSpacing.space8,
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                    )
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        avatarInitials(_name),
                        style: textTheme.titleMedium?.copyWith(
                          color:
                              Theme.of(context).colorScheme.onPrimaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: MitlistSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_isEditingName)
                  TextField(
                    controller: _nameController,
                    focusNode: _nameFocusNode,
                    style: textTheme.headlineSmall,
                    decoration: const InputDecoration(
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                      border: InputBorder.none,
                    ),
                    onSubmitted: (_) => _saveName(),
                    textInputAction: TextInputAction.done,
                  )
                else
                  Semantics(
                    button: true,
                    label: l10n.accountEditYourName,
                    child: GestureDetector(
                      onTap: _startEditingName,
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              _name,
                              style: textTheme.headlineSmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (ref
                                  .watch(billingStatusProvider)
                                  .valueOrNull
                                  ?.supporter ??
                              false) ...[
                            const SizedBox(width: MitlistSpacing.xs),
                            const SupporterBadge(size: 18),
                          ],
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: MitlistSpacing.sm),
                Text(
                  _email,
                  style: textTheme.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The household: its settings (members, invite, leave), the switcher when
  /// there is more than one, and what the household shares.
  Widget _buildHouseholdCard() {
    final l10n = AppLocalizations.of(context)!;
    final divider =
        Divider(color: Theme.of(context).colorScheme.outlineVariant);
    // Watched, not read, so the tick follows a switch made anywhere else.
    final activeId =
        resolveActiveGroupId(_households, ref.watch(currentGroupIdProvider));
    final active = _households.where((h) => h.id == activeId).firstOrNull;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (active != null) ...[
            // The household first: its name, and the way into its
            // settings, members and invites.
            _MenuRow(
              icon: const AppIcon(name: 'homeOutline'),
              label: active.name,
              value: active.memberCount == null
                  ? l10n.hubHouseholdSettings
                  : '${l10n.hubHouseholdSettings} · '
                      '${l10n.commonMember(active.memberCount!)}',
              onTap: () => GroupSettingsSheet.show(context, groupId: active.id),
            ),
            divider,
          ],
          if (_households.length >= 2) ...[
            ..._households.map((h) {
              final isActive = h.id == activeId;
              return Semantics(
                button: true,
                label: l10n.accountSwitchToHousehold(h.name),
                child: InkWell(
                  onTap: () async {
                    // Await the switch before navigating. `set` only
                    // publishes the new id after persisting it, and the hub
                    // reads the provider once on entry — navigating first
                    // means it reads the *previous* household and then
                    // writes that back over this selection.
                    await ref.read(currentGroupIdProvider.notifier).set(h.id);
                    if (!mounted) return;
                    context.goNamed('home');
                  },
                  borderRadius: BorderRadius.zero,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: MitlistSpacing.sm),
                      child: Row(
                        children: [
                          const SizedBox(width: MitlistSpacing.xl),
                          Expanded(
                            child: Text(
                              h.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(
                                    fontWeight: isActive
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                            ),
                          ),
                          if (isActive)
                            AppIcon(
                              name: 'check',
                              size: 18,
                              color: MitlistTones.of(context).primaryText,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
            divider,
          ],
          _MenuRow(
            icon: const AppIcon(name: 'calendarDays'),
            label: l10n.sharedCalendarsTitle,
            value: l10n.sharedCalendarsAccountRowValue,
            onTap: () => context.pushNamed('sharedCalendars'),
          ),
          divider,
          _MenuRow(
            icon: const AppIcon(name: 'tagOutline'),
            label: l10n.productsTitle,
            onTap: _activeHouseholdId == null
                ? null
                : () => context.pushNamed('products'),
          ),
          divider,
          _MenuRow(
            icon: const AppIcon(name: 'storeOutline'),
            label: l10n.shoppingLocationsTitle,
            onTap: _activeHouseholdId == null
                ? null
                : () => context.pushNamed('shoppingLocations'),
          ),
          divider,
          _MenuRow(
            icon: const AppIcon(name: 'homeOutline'),
            label: l10n.integrationsTitle,
            value: l10n.homeAssistantTitle,
            onTap: () => context.pushNamed('homeAssistantConnections'),
          ),
        ],
      ),
    );
  }

  Widget _buildPreferencesCard() {
    final l10n = AppLocalizations.of(context)!;
    final themeMode = ref.watch(themeModeProvider);
    final locale = ref.watch(localeProvider);

    return AppCard(
      child: Column(
        children: [
          _MenuRow(
            icon: const AppIcon(name: 'squares2x2'),
            label: l10n.appAreasTitle,
            value: appAreasSummary(l10n, ref.watch(appAreasProvider)),
            onTap: () => showAppAreasSheet(context),
          ),
          Divider(color: Theme.of(context).colorScheme.outlineVariant),
          if (ref.watch(widgetBridgeProvider).isSupported) ...[
            _MenuRow(
              icon: const AppIcon(name: 'devicePhoneMobile'),
              label: l10n.widgetsPageTitle,
              value: l10n.widgetsPageAccountRowValue,
              onTap: () => context.pushNamed('widgets'),
            ),
            Divider(color: Theme.of(context).colorScheme.outlineVariant),
          ],
          // One row: preferences are a gear in the inbox's app bar.
          _MenuRow(
            icon: const AppIcon(name: 'inbox'),
            label: l10n.accountNotificationInbox,
            onTap: () => context.pushNamed('notifications'),
          ),
          Divider(color: Theme.of(context).colorScheme.outlineVariant),
          // Guests have no email address, so there is nothing to switch.
          if (!_isGuest) ...[
            _MenuRow(
              icon: const AppIcon(name: 'inbox'),
              label: l10n.accountTipsEmailsTitle,
              value: l10n.accountTipsEmailsDescription,
              onTap: _isTipsEmailsBusy
                  ? null
                  : () => _setTipsEmailsEnabled(!_tipsEmailsEnabled),
              trailing: Switch.adaptive(
                value: _tipsEmailsEnabled,
                onChanged: _isTipsEmailsBusy ? null : _setTipsEmailsEnabled,
              ),
            ),
            Divider(color: Theme.of(context).colorScheme.outlineVariant),
          ],
          _MenuRow(
            icon: const AppIcon(name: 'sun'),
            label: l10n.accountDisplayRow,
            value: _displaySummary(l10n, themeMode, locale),
            onTap: () => showAppBottomSheet<void>(
              context: context,
              title: l10n.accountDisplayRow,
              body: const _DisplaySettings(),
            ),
          ),
          if (!_isGuest && _hasPassword && _passwordAuthEnabled) ...[
            Divider(color: Theme.of(context).colorScheme.outlineVariant),
            _MenuRow(
              icon: const AppIcon(name: 'key'),
              label: l10n.accountChangePasswordRow,
              onTap: _showPasswordSheet,
            ),
          ],
        ],
      ),
    );
  }

  /// Whether the server offers email + password sign-in. Assumed on until
  /// the server says otherwise, matching the login screen's fallback.
  bool get _passwordAuthEnabled =>
      ref.watch(oauthProvidersProvider).valueOrNull?.password ?? true;

  Widget _buildAboutCard() {
    final l10n = AppLocalizations.of(context)!;
    return AppCard(
      child: Column(
        children: [
          _MenuRow(
            icon: const AppIcon(name: 'informationCircle'),
            label: l10n.accountAboutRow,
            value: ref.watch(appVersionProvider).valueOrNull,
            onTap: _showAboutSheet,
          ),
          Divider(color: Theme.of(context).colorScheme.outlineVariant),
          _MenuRow(
            icon: const AppIcon(name: 'heart'),
            label: l10n.accountSupportRow,
            onTap: _openSupportPage,
          ),
        ],
      ),
    );
  }

  /// Version, server, terms and open data: looked up now and then, so they
  /// sit one tap away instead of filling You.
  void _showAboutSheet() {
    final l10n = AppLocalizations.of(context)!;
    final divider =
        Divider(color: Theme.of(context).colorScheme.outlineVariant);
    // Each link replaces this sheet rather than stacking a second one on it.
    void then(VoidCallback open) {
      Navigator.of(context).pop();
      open();
    }

    showAppBottomSheet<void>(
      context: context,
      title: l10n.accountAboutRow,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _MenuRow(
            icon: const AppIcon(name: 'identification'),
            label: l10n.accountTermsRow,
            onTap: () => then(_showTermsSheet),
          ),
          divider,
          _MenuRow(
            icon: const AppIcon(name: 'server'),
            label: l10n.accountOpenDataRow,
            onTap: () => then(_showOpenDataSheet),
          ),
          divider,
          _MenuRow(
            icon: const AppIcon(name: 'informationCircle'),
            label: l10n.accountVersion,
            value: ref.read(appVersionProvider).valueOrNull,
          ),
          divider,
          _MenuRow(
            icon: const AppIcon(name: 'server'),
            label: l10n.accountServerRow,
            value: Uri.tryParse(ApiConfig.baseUrl)?.host ?? ApiConfig.baseUrl,
          ),
        ],
      ),
    );
  }

  /// Premium status and its entry points.
  ///
  /// Hidden entirely when the server has no payment provider configured — a
  /// self-hosted instance never shows billing, mirroring the feedback card.
  Widget _buildPremiumCard() {
    final l10n = AppLocalizations.of(context)!;
    final status = ref.watch(billingStatusProvider).valueOrNull;
    if (status == null || !status.enabled) return const SizedBox.shrink();

    final sub = status.subscription;
    final theme = Theme.of(context);

    // Name the covered household when we can resolve it; a subscription can
    // also be live with no household chosen yet.
    String body;
    if (sub == null) {
      body = l10n.billingAccountCardFree(status.freeLimit);
    } else if (sub.primaryGroupId == null) {
      body = l10n.billingAccountCardUnassigned;
    } else {
      final household = _households
          .where((h) => h.id == sub.primaryGroupId)
          .map((h) => h.name)
          .firstOrNull;
      body = household == null
          ? l10n.billingAccountCardUnassigned
          : l10n.billingAccountCardActive(household);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
      child: AppCard(
        variant: AppCardVariant.filled,
        padding: AppCardPadding.md,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIcon(
                    name: 'star', color: MitlistTones.of(context).primaryText),
                const SizedBox(width: MitlistSpacing.sm),
                Expanded(
                  child: Text(
                    l10n.billingAccountCardTitle,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: MitlistSpacing.sm),
            Text(
              body,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (sub?.currentPeriodEnd != null) ...[
              const SizedBox(height: MitlistSpacing.xs),
              Text(
                sub!.cancelAtPeriodEnd
                    ? l10n.billingEndsOn(_formatDate(sub.currentPeriodEnd!))
                    : l10n.billingRenewsOn(_formatDate(sub.currentPeriodEnd!)),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: MitlistSpacing.md),
            SizedBox(
              width: double.infinity,
              child: AppButton(
                text: sub == null ? l10n.billingSubscribe : l10n.billingManage,
                variant: AppButtonVariant.solid,
                color: AppButtonColor.primary,
                onPressed: sub == null ? _openPremiumFlow : _openBillingPortal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The one-time supporter pack: a way to pay that gates nothing.
  ///
  /// Hidden when this server does not sell it, or when this client has no
  /// store to buy it through (an Android build against a web-only server).
  Widget _buildSupporterCard() {
    final l10n = AppLocalizations.of(context)!;
    final status = ref.watch(billingStatusProvider).valueOrNull;
    if (status == null || !status.supporterEnabled) {
      return const SizedBox.shrink();
    }
    if (!status.supporter && !billingCheckoutEnabled(status)) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
      child: AppCard(
        variant: AppCardVariant.filled,
        padding: AppCardPadding.md,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIcon(
                  name: status.supporter ? 'heartSolid' : 'heart',
                  color: MitlistTones.of(context).primaryText,
                ),
                const SizedBox(width: MitlistSpacing.sm),
                Expanded(
                  child: Text(
                    l10n.supporterCardTitle,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: MitlistSpacing.sm),
            Text(
              status.supporter
                  ? l10n.supporterCardActiveBody
                  : l10n.supporterCardBody,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (!status.supporter) ...[
              const SizedBox(height: MitlistSpacing.md),
              SizedBox(
                width: double.infinity,
                child: AppButton(
                  text: l10n.supporterBuy,
                  variant: AppButtonVariant.outline,
                  color: AppButtonColor.primary,
                  onPressed: () => showSupporterSheet(context),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime date) =>
      MaterialLocalizations.of(context).formatMediumDate(date.toLocal());

  /// Opens the premium flow for the active household. Without one there is
  /// nothing to make premium, so the flow is skipped.
  void _openPremiumFlow() {
    final groupId = _activeHouseholdId;
    if (groupId == null) return;
    context.pushNamed('premium', pathParameters: {'groupId': groupId});
  }

  Future<void> _openBillingPortal() async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final sub = ref.read(billingStatusProvider).valueOrNull?.subscription;
      final String url;
      switch (sub?.provider) {
        case 'apple':
          url = IapConfig.appleManageSubscriptionsUrl;
        case 'google':
          url = IapConfig.googleManageSubscriptionsUrl;
        default:
          final service = await ref.read(billingServiceProvider.future);
          url = await service.openPortal();
      }
      if (!mounted) return;
      final launched = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
        webOnlyWindowName: '_self',
      );
      if (!launched && mounted) {
        AppToast.error(context, l10n.billingPortalFailed);
      }
    } catch (_) {
      if (!mounted) return;
      AppToast.error(context, l10n.billingPortalFailed);
    }
  }

  Widget _buildFeedbackCard() {
    final l10n = AppLocalizations.of(context)!;
    if (!FeedbackConfig.isConfigured) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
      child: AppCard(
        variant: AppCardVariant.filled,
        padding: AppCardPadding.md,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIcon(
                  name: 'bolt',
                  color: MitlistTones.of(context).primaryText,
                ),
                const SizedBox(width: MitlistSpacing.sm),
                Expanded(
                  child: Text(
                    l10n.featureBoardBannerTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: MitlistSpacing.sm),
            Text(
              l10n.featureBoardBannerBody,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: MitlistSpacing.md),
            SizedBox(
              width: double.infinity,
              child: AppButton(
                text: l10n.featureBoardBannerAction,
                variant: AppButtonVariant.solid,
                color: AppButtonColor.primary,
                icon: const AppIcon(name: 'arrowRight'),
                onPressed: () => context.pushNamed('featureBoard'),
              ),
            ),
            const SizedBox(height: MitlistSpacing.sm),
            SizedBox(
              width: double.infinity,
              child: AppButton(
                text: l10n.accountSendFeedback,
                variant: AppButtonVariant.ghost,
                color: AppButtonColor.neutral,
                onPressed: () => showFeedbackSheet(context, ref),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openSupportPage() async {
    await launchUrl(
      Uri.parse('https://mitlist.me/#support'),
      mode: LaunchMode.externalApplication,
    );
  }

  void _showOpenDataSheet() {
    final l10n = AppLocalizations.of(context)!;
    showAppBottomSheet(
      context: context,
      title: l10n.accountOpenDataTitle,
      body: Builder(
        builder: (context) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.accountOpenDataBody,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _setTipsEmailsEnabled(bool enabled) async {
    if (_isTipsEmailsBusy) return;
    final previous = _tipsEmailsEnabled;
    // Flip first so the switch answers the tap; roll back if the save fails.
    setState(() {
      _isTipsEmailsBusy = true;
      _tipsEmailsEnabled = enabled;
    });
    try {
      // Queued offline-first, like the name.
      final account = await ref.read(accountRepositoryProvider.future);
      await account.queueProfileUpdate(tipsEmailsEnabled: enabled);
    } catch (e) {
      if (!mounted) return;
      setState(() => _tipsEmailsEnabled = previous);
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    } finally {
      if (mounted) setState(() => _isTipsEmailsBusy = false);
    }
  }

  Future<void> _setOcrTrainingEnabled(bool enabled) async {
    final userId = _userId;
    if (userId == null || _isOcrTrainingBusy) return;
    setState(() => _isOcrTrainingBusy = true);
    try {
      await _ocrTrainingData.setEnabled(userId, enabled);
      if (mounted) setState(() => _ocrTrainingEnabled = enabled);
    } catch (e) {
      if (!mounted) return;
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    } finally {
      if (mounted) setState(() => _isOcrTrainingBusy = false);
    }
  }

  Future<void> _exportOcrTrainingData() async {
    final userId = _userId;
    if (userId == null || _isOcrTrainingBusy) return;
    setState(() => _isOcrTrainingBusy = true);
    try {
      final archive = await _ocrTrainingData.exportArchive(userId);
      if (!mounted) return;
      if (archive == null) {
        AppToast.info(context,
            AppLocalizations.of(context)!.accountOcrTrainingExportEmpty);
        return;
      }
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(archive.path, mimeType: 'application/zip')],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    } finally {
      if (mounted) setState(() => _isOcrTrainingBusy = false);
    }
  }

  Future<void> _clearOcrTrainingData() async {
    final userId = _userId;
    if (userId == null || _isOcrTrainingBusy) return;
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: l10n.accountOcrTrainingClearTitle,
      body: Text(l10n.accountOcrTrainingClearBody),
      actions: [
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.outline,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        const SizedBox(width: MitlistSpacing.sm),
        AppButton(
          text: l10n.commonDelete,
          color: AppButtonColor.error,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    if (confirmed != true || !mounted) return;
    setState(() => _isOcrTrainingBusy = true);
    try {
      await _ocrTrainingData.clear(userId);
      if (!mounted) return;
      setState(() {
        _ocrTrainingEnabled = false;
        _ocrTrainingSamples = 0;
      });
    } finally {
      if (mounted) setState(() => _isOcrTrainingBusy = false);
    }
  }

  Future<void> _exportExpenses(String format) async {
    if (_isExporting || _activeHouseholdId == null) return;
    setState(() => _isExporting = true);
    try {
      final financeService = await ref.read(financeServiceProviderAsync.future);
      final groupId = _activeHouseholdId!;
      String data;
      String extension;
      String mime;

      if (format == 'csv') {
        data = await financeService.exportExpensesCsv(groupId);
        extension = 'csv';
        mime = 'text/csv';
      } else {
        final expenses = await financeService.exportExpensesJson(groupId);
        // Emit real, pretty-printed JSON. The old `.toString()` on the list
        // produced Dart's `[{key: value}]` notation (unquoted keys) — not valid
        // JSON, which is why the export read as a placeholder.
        data = const JsonEncoder.withIndent('  ')
            .convert(expenses.map((e) => e.toJson()).toList());
        extension = 'json';
        mime = 'application/json';
      }

      await _shareTextFile(data, 'mitlist_expenses.$extension', mime);
    } catch (e) {
      if (!mounted) return;
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  /// Hands a text file to the share sheet, or downloads it on the web: built
  /// from memory, so it needs no temporary directory (the web has none).
  Future<void> _shareTextFile(String text, String name, String mime) {
    return SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(utf8.encode(text), mimeType: mime, name: name),
        ],
        fileNameOverrides: [name],
      ),
    );
  }

  /// Everything the person may take with them, from the server, as one JSON
  /// file: their account and what is tied to it, and each household's
  /// content as they see it.
  Future<void> _exportEverything() async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      final authService = await ref.read(authServiceProviderAsync.future);
      final json = await authService.exportMyData();
      await _shareTextFile(json, 'mitlist_export.json', 'application/json');
    } on DataExportUnsupported {
      if (!mounted) return;
      AppToast.info(
          context, AppLocalizations.of(context)!.accountExportUnsupported);
    } catch (e) {
      if (!mounted) return;
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _exportCalendar() async {
    if (_isExporting || _activeHouseholdId == null) return;
    setState(() => _isExporting = true);
    try {
      final calendarService =
          await ref.read(calendarServiceProviderAsync.future);
      final groupId = _activeHouseholdId!;
      // A broad window so the export is useful: a year around today.
      final (:from, :to) = calendarExportWindow(DateTime.now());
      final ics = await calendarService.exportIcal(groupId, from, to);

      await _shareTextFile(ics, 'mitlist_calendar.ics', 'text/calendar');
    } catch (e) {
      if (!mounted) return;
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  void _copyExpensesJson() async {
    final l10n = AppLocalizations.of(context)!;
    if (_activeHouseholdId == null) return;
    try {
      final financeService = await ref.read(financeServiceProviderAsync.future);
      final expenses = await financeService.exportExpensesJson(
        _activeHouseholdId!,
      );
      final json = const JsonEncoder.withIndent('  ')
          .convert(expenses.map((e) => e.toJson()).toList());
      await Clipboard.setData(ClipboardData(text: json));
      if (!mounted) return;
      AppToast.success(context, l10n.accountJSONCopied);
    } catch (e) {
      if (!mounted) return;
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    }
  }

  Future<void> _showConvertGuestSheet() async {
    final l10n = AppLocalizations.of(context)!;
    final conversion = await showAppBottomSheet<_GuestConversion>(
      context: context,
      title: l10n.accountCreateAccountTitle,
      body: const _ConvertGuestBody(),
    );
    if (conversion == null || !mounted) return;
    // A server with no email provider sends no code: it upgraded the guest
    // at once.
    if (conversion.upgraded) {
      await _welcomeFullAccount();
      return;
    }
    // Otherwise the server mailed a code and keeps the account a guest until
    // it is entered; the conversion is not real before that. The code proves
    // this conversion only, so the sheet names its claim (a v1.0.5 server
    // answers none), and the page keeps both until the code is in, so it can
    // ask for it again later.
    final claim = conversion.claim;
    if (_userId != null) {
      final pending =
          PendingGuestConversion(email: conversion.email, claim: claim);
      await pending.save(await SharedPreferences.getInstance(), _userId!);
    }
    if (!mounted) return;
    await _finishVerification(conversion.email, claim: claim);
  }

  /// Runs the verification sheet for [email] and, on success, turns the
  /// half-made guest into the real account it now is.
  Future<void> _finishVerification(String email, {String? claim}) async {
    final l10n = AppLocalizations.of(context)!;
    final verified = await showEmailVerificationSheet(
      context: context,
      ref: ref,
      email: email,
      claim: claim,
    );
    if (!mounted) return;
    if (!verified) {
      AppToast.info(context, l10n.accountVerifyLater);
      await _loadData();
      return;
    }
    final userId = _userId;
    if (userId != null) {
      await PendingGuestConversion.clear(
          await SharedPreferences.getInstance(), userId);
    }
    if (!mounted) return;
    await _welcomeFullAccount();
  }

  /// The guest is a full account now: the app stops treating it as a guest.
  Future<void> _welcomeFullAccount() async {
    ref.read(isGuestProvider.notifier).state = false;
    ref.read(authStateProvider.notifier).state = true;
    AppToast.success(
        context, AppLocalizations.of(context)!.accountCreatedWelcome);
    await _loadData();
  }

  /// A guest who gave an email but never entered the code. Shown in place
  /// of the upgrade card until the address is proven.
  Widget _buildPendingVerificationCard() {
    final l10n = AppLocalizations.of(context)!;
    final pending = _pendingConversion;
    if (!_isGuest || pending == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
      child: AppCard(
        variant: AppCardVariant.filled,
        padding: AppCardPadding.md,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIcon(
                  name: 'informationCircle',
                  color: MitlistTones.of(context).primaryText,
                ),
                const SizedBox(width: MitlistSpacing.sm),
                Expanded(
                  child: Text(
                    l10n.accountVerifyPendingTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: MitlistSpacing.sm),
            Text(
              l10n.accountVerifyPendingBody(pending.email),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: MitlistSpacing.md),
            SizedBox(
              width: double.infinity,
              child: AppButton(
                text: l10n.accountVerifyEnterCode,
                variant: AppButtonVariant.solid,
                color: AppButtonColor.primary,
                onPressed: () =>
                    _finishVerification(pending.email, claim: pending.claim),
              ),
            ),
            const SizedBox(height: MitlistSpacing.sm),
            // The code may never come: a typo, or someone else proved the
            // address first. A new conversion replaces the old claim.
            SizedBox(
              width: double.infinity,
              child: AppButton(
                text: l10n.accountVerifyUseDifferentAddress,
                variant: AppButtonVariant.ghost,
                color: AppButtonColor.neutral,
                onPressed: _showConvertGuestSheet,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Upgrades the guest through [provider]. The backend carries the link
  /// token through the round-trip and the callback screen brings us back.
  Future<void> _startOAuthLink(String provider) async {
    final l10n = AppLocalizations.of(context)!;
    setState(() => _linkingProvider = provider);
    try {
      final authService = await ref.read(authServiceProviderAsync.future);
      final linkToken = await authService.createOAuthLinkToken();
      final launch = await launchOAuthProvider(
        ref,
        provider: provider,
        rememberMe: true,
        linkToken: linkToken,
      );
      if (!mounted) return;
      switch (launch.outcome) {
        case OAuthLaunchOutcome.unsupported:
          setState(() => _linkingProvider = null);
          AppToast.error(context, l10n.authLoginOAuthUnsupported(provider));
        case OAuthLaunchOutcome.redirecting:
          break;
        case OAuthLaunchOutcome.completed:
          setState(() => _linkingProvider = null);
          final callback = Uri.parse(launch.callbackUrl!);
          context.go('/auth/callback?${callback.query}');
        case OAuthLaunchOutcome.pendingDeepLink:
        case OAuthLaunchOutcome.cancelled:
          setState(() => _linkingProvider = null);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _linkingProvider = null);
      AppToast.error(context, friendlyErrorMessage(e, l10n));
    }
  }

  /// Google and Apple first: one tap, no code to type, no password to
  /// remember. Email and password stays as the fallback for people without
  /// either, or on a server that offers nothing else. While an email upgrade
  /// waits for its code, the pending card offers the email path and this one
  /// only Google and Apple.
  Widget _buildGuestUpgradeCard() {
    final l10n = AppLocalizations.of(context)!;
    if (!_isGuest) return const SizedBox.shrink();
    final offerEmail = _pendingConversion == null;
    final providers = ref.watch(oauthProvidersProvider).valueOrNull ??
        (
          google: false,
          apple: false,
          password: true,
          guest: false,
          passwordReset: true,
          signup: SignupMode.open,
        );
    final hasOAuth = providers.google || providers.apple;
    if (!hasOAuth && !(providers.password && offerEmail)) {
      return const SizedBox.shrink();
    }
    final busy = _linkingProvider != null;

    return Padding(
      key: _guestUpgradeKey,
      padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
      child: AppCard(
        variant: AppCardVariant.filled,
        padding: AppCardPadding.md,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                AppIcon(
                  name: 'star',
                  color: MitlistTones.of(context).primaryText,
                ),
                const SizedBox(width: MitlistSpacing.sm),
                Expanded(
                  child: Text(
                    l10n.accountGuestTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: MitlistSpacing.sm),
            Text(
              l10n.accountGuestDesc,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: MitlistSpacing.md),
            if (providers.google) ...[
              AppButton(
                text: l10n.authLoginGoogle,
                icon: const GoogleLogo(size: 20),
                variant: AppButtonVariant.outline,
                color: AppButtonColor.neutral,
                isLoading: _linkingProvider == 'google',
                onPressed: busy ? null : () => _startOAuthLink('google'),
              ),
              const SizedBox(height: MitlistSpacing.sm),
            ],
            if (providers.apple) ...[
              AppButton(
                text: l10n.authLoginApple,
                icon: const AppIcon(name: 'apple', size: 20),
                variant: AppButtonVariant.outline,
                color: AppButtonColor.neutral,
                isLoading: _linkingProvider == 'apple',
                onPressed: busy ? null : () => _startOAuthLink('apple'),
              ),
              const SizedBox(height: MitlistSpacing.sm),
            ],
            if (providers.password && offerEmail)
              AppButton(
                text: hasOAuth
                    ? l10n.accountUpgradeWithEmail
                    : l10n.accountCreateFullAccount,
                variant:
                    hasOAuth ? AppButtonVariant.ghost : AppButtonVariant.solid,
                color:
                    hasOAuth ? AppButtonColor.neutral : AppButtonColor.primary,
                onPressed: busy ? null : _showConvertGuestSheet,
              ),
          ],
        ),
      ),
    );
  }

  /// Exports, then the developer-facing OCR training rows behind "Advanced".
  Widget _buildDataCard() {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final events = ProductEvents.instance;
    return AppCard(
      child: Column(
        children: [
          // Off until the person turns it on (D-25); only offered by a build
          // that can send them.
          if (events.isAvailable && _userId != null) ...[
            _MenuRow(
              icon: const AppIcon(name: 'chartBar'),
              label: l10n.accountProductEventsTitle,
              value: l10n.accountProductEventsBody,
              onTap: () => _setProductEvents(!events.consented),
              trailing: Switch.adaptive(
                value: events.consented,
                onChanged: _setProductEvents,
              ),
            ),
            Divider(color: scheme.outlineVariant),
          ],
          _MenuRow(
            icon: const AppIcon(name: 'arrowDownTray'),
            label: l10n.accountExportRow,
            value: l10n.accountExportRowValue,
            onTap: _showExportSheet,
          ),
          Divider(color: scheme.outlineVariant),
          _MenuRow(
            icon: const AppIcon(name: 'cog6Tooth'),
            label: l10n.accountAdvancedRow,
            value: l10n.accountAdvancedRowValue,
            onTap: () => setState(() => _showAdvanced = !_showAdvanced),
            trailing: AppIcon(
              name: _showAdvanced ? 'chevronUp' : 'chevronDown',
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (_showAdvanced) ...[
            Divider(color: scheme.outlineVariant),
            _MenuRow(
              icon: const AppIcon(name: 'documentScanner'),
              label: l10n.accountOcrTrainingTitle,
              value: l10n.accountOcrTrainingDescription,
              onTap: _userId == null || _isOcrTrainingBusy
                  ? null
                  : () => _setOcrTrainingEnabled(!_ocrTrainingEnabled),
              trailing: Switch.adaptive(
                value: _ocrTrainingEnabled,
                onChanged: _userId == null || _isOcrTrainingBusy
                    ? null
                    : _setOcrTrainingEnabled,
              ),
            ),
            Divider(color: scheme.outlineVariant),
            _MenuRow(
              icon: const AppIcon(name: 'arrowDownTray'),
              label: l10n.accountOcrTrainingExport,
              value: l10n.accountOcrTrainingSamples(_ocrTrainingSamples),
              onTap: _isOcrTrainingBusy || _ocrTrainingSamples == 0
                  ? null
                  : _exportOcrTrainingData,
            ),
            if (_ocrTrainingSamples > 0) ...[
              Divider(color: scheme.outlineVariant),
              _MenuRow(
                icon: const AppIcon(name: 'trashOutline'),
                label: l10n.accountOcrTrainingClear,
                onTap: _isOcrTrainingBusy ? null : _clearOcrTrainingData,
              ),
            ],
          ],
        ],
      ),
    );
  }

  Future<void> _setProductEvents(bool on) async {
    await ProductEvents.instance.setConsent(on);
    if (mounted) setState(() {});
  }

  /// One sheet for every export: all of the person's data, and the active
  /// household's expenses as CSV or JSON and its calendar.
  void _showExportSheet() {
    final l10n = AppLocalizations.of(context)!;
    void run(VoidCallback action) {
      Navigator.of(context).pop();
      action();
    }

    showAppBottomSheet<void>(
      context: context,
      title: l10n.accountExportRow,
      body: Builder(
        builder: (sheetContext) {
          final divider =
              Divider(color: Theme.of(sheetContext).colorScheme.outlineVariant);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _MenuRow(
                icon: const AppIcon(name: 'arrowDownTray'),
                label: l10n.accountExportEverything,
                onTap: _isExporting ? null : () => run(_exportEverything),
              ),
              if (_activeHouseholdId != null) ...[
                divider,
                _MenuRow(
                  icon: const AppIcon(name: 'arrowDownTray'),
                  label: l10n.accountExportCSV,
                  onTap: _isExporting
                      ? null
                      : () => run(() => _exportExpenses('csv')),
                ),
                divider,
                _MenuRow(
                  icon: const AppIcon(name: 'arrowDownTray'),
                  label: l10n.accountShareJSON,
                  onTap: _isExporting
                      ? null
                      : () => run(() => _exportExpenses('json')),
                ),
                divider,
                _MenuRow(
                  icon: const AppIcon(name: 'copy'),
                  label: l10n.accountCopyJSON,
                  onTap: () => run(_copyExpensesJson),
                ),
                divider,
                _MenuRow(
                  icon: const AppIcon(name: 'arrowDownTray'),
                  label: l10n.accountExportCalendar,
                  onTap: _isExporting ? null : () => run(_exportCalendar),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildDangerZone() {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          child: AppButton(
            text: l10n.accountLogOut,
            variant: AppButtonVariant.outline,
            color: AppButtonColor.neutral,
            size: AppButtonSize.lg,
            onPressed: _onLogout,
          ),
        ),
        const SizedBox(height: MitlistSpacing.sm),
        SizedBox(
          width: double.infinity,
          child: AppButton(
            text: l10n.accountDeleteAccountButton,
            variant: AppButtonVariant.ghost,
            color: AppButtonColor.error,
            size: AppButtonSize.lg,
            onPressed: _confirmDeleteAccount,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // The OAuth callback flips this once a guest has been upgraded; the
    // profile on screen is stale from that moment.
    ref.listen<bool>(isGuestProvider, (previous, next) {
      if (previous != null && previous != next) _loadData();
    });
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.accountAppBarTitle,
        showStandardActions: false,
        // This screen lives outside the tab shell, so a fresh page load —
        // Polar's success URL, the OAuth callback, a bookmark — has nothing
        // to pop and no tabs either. Give it a way home.
        leading: (GoRouter.maybeOf(context)?.canPop() ?? true)
            ? null
            : IconButton(
                icon: const Icon(Icons.home_outlined),
                tooltip: l10n.navHome,
                onPressed: () => context.go('/home'),
              ),
      ),
      body: RefreshIndicator(
        color: Theme.of(context).colorScheme.primary,
        onRefresh: _loadData,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(MitlistSpacing.md),
          children: [
            if (_error != null) ...[
              AppAlert(type: AppAlertType.error, message: _error!),
              const SizedBox(height: MitlistSpacing.md),
              AppButton(
                text: l10n.commonRetry,
                onPressed: _loadData,
              ),
              const SizedBox(height: MitlistSpacing.md),
            ],
            if (_isLoading) ...[
              _buildSkeletonProfileCard(),
              const SizedBox(height: MitlistSpacing.md),
            ] else ...[
              _buildProfileCard(),
              const SizedBox(height: MitlistSpacing.md),
            ],
            // Only what needs the person's attention sits above their
            // household: finishing sign-up. Plans, support and feedback live
            // with About.
            _buildPendingVerificationCard(),
            _buildGuestUpgradeCard(),
            if (_households.isNotEmpty) ...[
              _SectionLabel(l10n.accountHouseholdSection),
              _buildHouseholdCard(),
              const SizedBox(height: MitlistSpacing.lg),
            ],
            _SectionLabel(l10n.accountPreferencesSection),
            _buildPreferencesCard(),
            const SizedBox(height: MitlistSpacing.lg),
            _SectionLabel(l10n.accountDataSection),
            _buildDataCard(),
            const SizedBox(height: MitlistSpacing.lg),
            _SectionLabel(l10n.accountAboutSection),
            _buildPremiumCard(),
            _buildAboutCard(),
            const SizedBox(height: MitlistSpacing.md),
            _buildSupporterCard(),
            _buildFeedbackCard(),
            const SizedBox(height: MitlistSpacing.lg),
            _buildDangerZone(),
          ],
        ),
      ),
    );
  }
}

/// A setting's current value in a row's trailing menu: body size, muted,
/// so it reads as the answer and not as a second label.
TextStyle? _dropdownValueStyle(BuildContext context) {
  final theme = Theme.of(context);
  return theme.textTheme.bodyMedium?.copyWith(
    color: theme.colorScheme.onSurfaceVariant,
  );
}

/// The value a row's menu shows when closed: right-aligned and cut short
/// with an ellipsis, so a long choice at large text keeps to the row.
Widget _dropdownValue(String text) => Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
    );

/// "System" / "Dark · Deutsch": what the display row is set to, in one line.
String _displaySummary(
  AppLocalizations l10n,
  ThemeMode themeMode,
  Locale? locale,
) {
  final appearance = switch (themeMode) {
    ThemeMode.system => l10n.accountAppearanceSystem,
    ThemeMode.light => l10n.accountAppearanceLight,
    ThemeMode.dark => l10n.accountAppearanceDark,
  };
  final language = locale == null
      ? null
      : LocaleNotifier.availableLanguages[locale.languageCode];
  return language == null ? appearance : '$appearance · $language';
}

/// How the app looks and which language it speaks, set once and rarely
/// again, so they sit behind one row on You instead of five.
class _DisplaySettings extends ConsumerWidget {
  const _DisplaySettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final themeMode = ref.watch(themeModeProvider);
    final textSize = ref.watch(textSizeProvider);
    final boldText = ref.watch(boldTextProvider);
    final locale = ref.watch(localeProvider);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _MenuRow(
          icon: const AppIcon(name: 'sun'),
          label: l10n.accountAppearance,
          trailing: DropdownButton<ThemeMode>(
            style: _dropdownValueStyle(context),
            value: themeMode,
            underline: const SizedBox.shrink(),
            isDense: true,
            isExpanded: true,
            selectedItemBuilder: (_) => [
              _dropdownValue(l10n.accountAppearanceSystem),
              _dropdownValue(l10n.accountAppearanceLight),
              _dropdownValue(l10n.accountAppearanceDark),
            ],
            items: [
              DropdownMenuItem(
                  value: ThemeMode.system,
                  child: Text(l10n.accountAppearanceSystem)),
              DropdownMenuItem(
                  value: ThemeMode.light,
                  child: Text(l10n.accountAppearanceLight)),
              DropdownMenuItem(
                  value: ThemeMode.dark,
                  child: Text(l10n.accountAppearanceDark)),
            ],
            onChanged: (mode) {
              if (mode != null) {
                ref.read(themeModeProvider.notifier).set(mode);
              }
            },
          ),
        ),
        Divider(color: Theme.of(context).colorScheme.outlineVariant),
        _MenuRow(
          icon: const AppIcon(name: 'textFields'),
          label: l10n.accountTextSize,
          trailing: DropdownButton<TextSizeOption>(
            style: _dropdownValueStyle(context),
            value: textSize,
            underline: const SizedBox.shrink(),
            isDense: true,
            isExpanded: true,
            selectedItemBuilder: (_) => [
              _dropdownValue(l10n.accountTextSizeSmall),
              _dropdownValue(l10n.accountTextSizeDefault),
              _dropdownValue(l10n.accountTextSizeLarge),
              _dropdownValue(l10n.accountTextSizeExtraLarge),
            ],
            items: [
              DropdownMenuItem(
                  value: TextSizeOption.small,
                  child: Text(l10n.accountTextSizeSmall)),
              DropdownMenuItem(
                  value: TextSizeOption.defaultSize,
                  child: Text(l10n.accountTextSizeDefault)),
              DropdownMenuItem(
                  value: TextSizeOption.large,
                  child: Text(l10n.accountTextSizeLarge)),
              DropdownMenuItem(
                  value: TextSizeOption.extraLarge,
                  child: Text(l10n.accountTextSizeExtraLarge)),
            ],
            onChanged: (option) {
              if (option != null) {
                ref.read(textSizeProvider.notifier).set(option);
              }
            },
          ),
        ),
        Divider(color: Theme.of(context).colorScheme.outlineVariant),
        _MenuRow(
          icon: const AppIcon(name: 'formatBold'),
          label: l10n.accountBoldText,
          value: l10n.accountBoldTextHint,
          onTap: () => ref.read(boldTextProvider.notifier).set(!boldText),
          trailing: Switch.adaptive(
            value: boldText,
            onChanged: (enabled) =>
                ref.read(boldTextProvider.notifier).set(enabled),
          ),
        ),
        Divider(color: Theme.of(context).colorScheme.outlineVariant),
        _MenuRow(
          icon: const AppIcon(name: 'palette'),
          label: l10n.accountAccent,
          value: accentDisplayName(l10n, ref.watch(accentProvider)),
          onTap: () => showAccentPickerSheet(context),
        ),
        Divider(color: Theme.of(context).colorScheme.outlineVariant),
        _MenuRow(
          icon: const AppIcon(name: 'language'),
          label: l10n.accountLanguage,
          trailing: DropdownButton<Locale?>(
            style: _dropdownValueStyle(context),
            value: locale,
            underline: const SizedBox.shrink(),
            isDense: true,
            isExpanded: true,
            selectedItemBuilder: (_) => [
              _dropdownValue(l10n.accountLanguageSystem),
              for (final name in LocaleNotifier.availableLanguages.values)
                _dropdownValue(name),
            ],
            items: [
              DropdownMenuItem(
                  value: null, child: Text(l10n.accountLanguageSystem)),
              ...LocaleNotifier.availableLanguages.entries.map(
                (e) => DropdownMenuItem(
                    value: Locale(e.key), child: Text(e.value)),
              ),
            ],
            onChanged: (loc) {
              ref.read(localeProvider.notifier).set(loc);
            },
          ),
        ),
      ],
    );
  }
}

/// The small heading over one of You's groups of rows.
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(
        left: MitlistSpacing.xs,
        bottom: MitlistSpacing.sm,
      ),
      child: Semantics(
        header: true,
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  final Widget icon;
  final String label;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _MenuRow({
    required this.icon,
    required this.label,
    this.value,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      enabled: onTap != null,
      label: value == null ? label : '$label, $value',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.zero,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
          child: Row(
            children: [
              icon,
              const SizedBox(width: MitlistSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: Theme.of(context).textTheme.bodyMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (value != null)
                      Text(
                        value!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                  ],
                ),
              ),
              // Flexible so a long value (a language, large text) shares
              // the row instead of pushing past its edge.
              if (trailing != null)
                Flexible(child: trailing!)
              else if (onTap != null)
                AppIcon(
                    name: 'chevronRight',
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the email upgrade sheet answers: the address the guest gave, the
/// claim its emailed code proves, and whether the server made the guest a
/// full account at once (no email provider, so no code).
typedef _GuestConversion = ({String email, String? claim, bool upgraded});

/// The email upgrade form. Owns its fields so they live exactly as long as
/// the sheet does, closing animation included; pops with the conversion the
/// server answered.
class _ConvertGuestBody extends ConsumerStatefulWidget {
  const _ConvertGuestBody();

  @override
  ConsumerState<_ConvertGuestBody> createState() => _ConvertGuestBodyState();
}

class _ConvertGuestBodyState extends ConsumerState<_ConvertGuestBody> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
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
      Navigator.of(context).pop<_GuestConversion>(
        (
          email: email,
          claim: pair.claim,
          upgraded: pair.user?.isGuest == false
        ),
      );
    } catch (e) {
      if (!mounted) return;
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
