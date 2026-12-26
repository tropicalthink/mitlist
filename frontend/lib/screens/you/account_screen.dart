import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/auth_models.dart';
import '../../models/group_models.dart';
import '../../providers/app_areas_provider.dart';
import '../../sheets/app_areas_sheet.dart';
import '../../providers/auth_provider.dart'
    show authServiceProviderAsync, authStateProvider, isGuestProvider;
import '../../providers/group_provider.dart';
import '../../providers/home_widgets_provider.dart' show widgetBridgeProvider;
import '../../providers/oauth_provider.dart';
import '../../providers/theme_provider.dart';
import '../../providers/text_settings_provider.dart';
import '../../providers/locale_provider.dart';
import '../../providers/list_provider.dart' show appDatabaseProvider;
import '../../providers/account_provider.dart';
import '../../providers/outbox_provider.dart' show connectivityServiceProvider;
import '../../repositories/account_repository.dart';
import '../../providers/billing_provider.dart';
import '../../router.dart' show currentGroupIdProvider;
import '../../services/auth_service.dart' show AuthService;
import '../../services/app_version.dart';
import '../../services/pending_guest_conversion.dart';
import '../../services/scan/ocr_training_data_service.dart';
import '../../sheets/accent_picker_sheet.dart';
import '../../sheets/email_verification_sheet.dart';
import '../../sheets/save_account_sheet.dart'
    show ConvertGuestBody, GuestConversion, showSaveAccountSheet;
import '../../sheets/group_settings_sheet.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../widgets/alert.dart';
import '../../widgets/former_households_card.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/app_input.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/settings_list.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/supporter_badge.dart';
import '../../l10n/app_localizations.dart';
import '../../utils/friendly_error.dart';
import '../../utils/active_group_context.dart';

import '../../widgets/app_toast.dart';
import '../../utils/password_policy.dart';
import '../../utils/hub_helpers.dart' show avatarInitials;
import 'account_leaving.dart';
import '../../utils/silent_failure.dart';
import '../../widgets/app_refresh.dart';

/// You (/you): the person, their household, how the app behaves for them,
/// their account, and a way to log out. One screen for a typical person:
/// everything looked up rarely is one row away (Your data, About and
/// support, Connections, Notifications), and the household's own settings
/// live with the household.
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

  /// A guest's email upgrade still waiting for its code, or null.
  PendingGuestConversion? _pendingConversion;

  /// False for an account a Google or Apple sign-in made: no password to
  /// change.
  bool _hasPassword = true;

  /// [_isGuest] and [_hasPassword] are read, not their starting values.
  bool _accountKnown = false;
  bool _isEditingName = false;
  List<Group> _households = [];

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

    final pendingConversion = user.isGuest
        ? PendingGuestConversion.read(
            await SharedPreferences.getInstance(), user.id)
        : null;
    if (!mounted) return;
    // Whose account this is does not wait for the households.
    setState(() {
      _isGuest = user!.isGuest;
      _pendingConversion = pendingConversion;
      _hasPassword = user.hasPassword;
      _accountKnown = true;
    });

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

    if (!mounted) return;
    setState(() {
      _name = user!.fullName;
      _email = user.email;
      _userId = user.id;
      _households = households;
      _isLoading = false;
      _error = null;
    });
  }

  /// Background refresh behind a cache-first load. Failures are silent: the
  /// screen already shows the saved profile, and the next open retries.
  Future<void> _refreshProfile(AuthService authService) async {
    User fresh;
    try {
      fresh = await authService.getMe();
      // A rename still queued offline is newer than any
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
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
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

  /// The email upgrade where the server takes it, else the sheet with
  /// whatever sign-in it offers.
  Future<void> _createAccountInstead() async {
    final password =
        ref.read(oauthProvidersProvider).valueOrNull?.password ?? true;
    if (password && _pendingConversion == null) {
      return _showConvertGuestSheet();
    }
    return _openSaveAccount();
  }

  Future<void> _onLogout() async {
    if (_isSaving) return;
    if (_isGuest && !await _guestLogsOutAnyway()) return;
    _isSaving = true;
    try {
      if (!mounted ||
          !await outboxLetsAccountGo(context, ref, deleting: false)) {
        _isSaving = false;
        return;
      }
      await _sendAccountChanges();
      if (_userId != null) await _ocrTrainingData.clear(_userId!);
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    try {
      final authService = await ref.read(authServiceProviderAsync.future);
      await authService.logout();
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    // logout() clears the tokens even when its network cleanup fails, so the
    // auth state must flip regardless of what the wipe below does — otherwise
    // a throw leaves a tokenless session the router still treats as signed in
    // and bounces straight back into the app.
    ref.read(authStateProvider.notifier).state = false;
    try {
      await ref.read(appDatabaseProvider).clearAllUserData();
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    // The router has left this screen by now, and forgets the household
    // (routerProvider); its ref is gone.
    if (mounted) context.goNamed('welcome');
    _isSaving = false;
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
                  FieldName(
                      name: l10n.accountYourName,
                      controller: _nameController,
                      child: TextField(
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
                      ))
                else
                  AppTap(
                    label: '$_name. ${l10n.accountEditYourName}',
                    onTap: _startEditingName,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                          minHeight: MitlistSpacing.space11),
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
                // A guest's address is one the server made up: it says
                // nothing to them.
                if (!_isGuest) ...[
                  // The name's own height already leaves the gap.
                  if (_isEditingName) const SizedBox(height: MitlistSpacing.sm),
                  Text(
                    _email,
                    style: textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showConvertGuestSheet({String? email}) async {
    final l10n = AppLocalizations.of(context)!;
    final conversion = await showAppBottomSheet<GuestConversion>(
      context: context,
      title: l10n.accountCreateAccountTitle,
      body: ConvertGuestBody(email: email),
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
      canChangeAddress: true,
    );
    if (!mounted) return;
    if (verified == null) return _showConvertGuestSheet(email: email);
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
                onPressed: () => _showConvertGuestSheet(email: pending.email),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A guest saves their account (Google, Apple, or email and its code)
  /// through the same sheet the lists and Home offer.
  Future<void> _openSaveAccount() async {
    final l10n = AppLocalizations.of(context)!;
    await showSaveAccountSheet(
      context,
      householdName: _activeHousehold?.name ?? '',
      title: l10n.accountGuestSaveRow,
    );
    // An email upgrade may now wait for its code, or be done.
    if (mounted) await _loadData();
  }

  /// A guest's one quiet line: what they are, and the way to keep it.
  Widget _buildGuestRow(AppLocalizations l10n) {
    if (!_isGuest) return const SizedBox.shrink();
    final providers = ref.watch(oauthProvidersProvider).valueOrNull;
    final hasOAuth =
        (providers?.google ?? false) || (providers?.apple ?? false);
    final email = (providers?.password ?? true) && _pendingConversion == null;
    // While an email upgrade waits for its code, its card above offers
    // another address; this line only adds Google and Apple.
    if (!hasOAuth && !email) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
      child: SettingsSection(
        children: [
          SettingsRow(
            icon: AppIcon(
              name: 'star',
              color: MitlistTones.of(context).primaryText,
            ),
            label: l10n.accountGuestSaveRow,
            subtitle: l10n.accountGuestTitle,
            onTap: _openSaveAccount,
          ),
        ],
      ),
    );
  }

  Group? get _activeHousehold {
    // Watched, not read, so the row follows a switch made anywhere else.
    final activeId =
        resolveActiveGroupId(_households, ref.watch(currentGroupIdProvider));
    return _households.where((h) => h.id == activeId).firstOrNull;
  }

  /// The household in use, the way into its settings, and the switch for
  /// someone in more than one. Everything the household owns (members,
  /// money, zones, products, shops) is in its settings.
  Widget _buildHouseholdSection(AppLocalizations l10n) {
    final active = _activeHousehold;
    return SettingsSection(
      title: l10n.accountHouseholdSection,
      children: [
        if (active != null)
          SettingsRow(
            icon: const AppIcon(name: 'homeOutline'),
            label: active.name,
            subtitle: active.memberCount == null
                ? l10n.hubHouseholdSettings
                : '${l10n.hubHouseholdSettings} · '
                    '${l10n.commonMember(active.memberCount!)}',
            onTap: () => GroupSettingsSheet.show(context, groupId: active.id),
          ),
        if (_households.length >= 2)
          SettingsRow(
            icon: const AppIcon(name: 'arrowPath'),
            label: l10n.accountSwitchHousehold,
            value: '${_households.length}',
            onTap: _showHouseholdPicker,
          ),
      ],
    );
  }

  /// Every household the person lives in, the one in use ticked; a tap
  /// switches to it and opens its Home.
  void _showHouseholdPicker() {
    final l10n = AppLocalizations.of(context)!;
    final activeId = _activeHousehold?.id;
    showAppBottomSheet<void>(
      context: context,
      title: l10n.accountSwitchHousehold,
      body: Builder(
        builder: (sheetContext) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, h) in _households.indexed) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  color: Theme.of(sheetContext).colorScheme.outlineVariant,
                ),
              SettingsRow(
                semanticsLabel: l10n.accountSwitchToHousehold(h.name),
                selected: h.id == activeId,
                icon: const AppIcon(name: 'homeOutline'),
                label: h.name,
                subtitle: h.memberCount == null
                    ? null
                    : l10n.commonMember(h.memberCount!),
                trailing: h.id == activeId
                    ? AppIcon(
                        name: 'check',
                        color: MitlistTones.of(sheetContext).primaryText,
                      )
                    : const SizedBox(width: MitlistSpacing.lg),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  // Await the switch before navigating. `set` only
                  // publishes the new id after persisting it, and the hub
                  // reads the provider once on entry — navigating first
                  // means it reads the *previous* household and then
                  // writes that back over this selection.
                  await ref.read(currentGroupIdProvider.notifier).set(h.id);
                  if (!mounted) return;
                  context.goNamed('home');
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Shared calendars, home screen widgets and Home Assistant: what connects
  /// mitlist to the rest of the phone and the home. Calendars and Home
  /// Assistant need a household; widgets need a platform that has them.
  List<({String icon, String label, String? subtitle, String route})>
      _connections(AppLocalizations l10n) => [
            if (_households.isNotEmpty)
              (
                icon: 'calendarDays',
                label: l10n.sharedCalendarsTitle,
                subtitle: l10n.sharedCalendarsAccountRowValue,
                route: 'sharedCalendars',
              ),
            if (ref.watch(widgetBridgeProvider).isSupported)
              (
                icon: 'devicePhoneMobile',
                label: l10n.widgetsPageTitle,
                subtitle: l10n.widgetsPageAccountRowValue,
                route: 'widgets',
              ),
            if (_households.isNotEmpty)
              (
                icon: 'homeOutline',
                label: l10n.integrationsTitle,
                subtitle: l10n.homeAssistantTitle,
                route: 'homeAssistantConnections',
              ),
          ];

  void _showConnectionsSheet() {
    final l10n = AppLocalizations.of(context)!;
    final connections = _connections(l10n);
    showAppBottomSheet<void>(
      context: context,
      title: l10n.accountConnectionsRow,
      body: Builder(
        builder: (sheetContext) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, c) in connections.indexed) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  color: Theme.of(sheetContext).colorScheme.outlineVariant,
                ),
              SettingsRow(
                icon: AppIcon(name: c.icon),
                label: c.label,
                subtitle: c.subtitle,
                // Each one replaces this sheet rather than opening over it.
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  context.pushNamed(c.route);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// How the app behaves for this person, on this phone.
  Widget _buildPreferencesSection(AppLocalizations l10n) {
    final connections = _connections(l10n);
    return SettingsSection(
      title: l10n.accountPreferencesSection,
      children: [
        // Settings first; the inbox itself is the bell on every tab.
        SettingsRow(
          icon: const AppIcon(name: 'bellOutline'),
          label: l10n.accountNotificationsRow,
          onTap: () => context.pushNamed('notificationPreferences'),
        ),
        SettingsRow(
          icon: const AppIcon(name: 'sun'),
          label: l10n.accountDisplayRow,
          value: _displaySummary(
              l10n, ref.watch(themeModeProvider), ref.watch(localeProvider)),
          onTap: () => showAppBottomSheet<void>(
            context: context,
            title: l10n.accountDisplayRow,
            titleIn: (l10n) => l10n.accountDisplayRow,
            body: const _DisplaySettings(),
          ),
        ),
        SettingsRow(
          icon: const AppIcon(name: 'squares2x2'),
          label: l10n.appAreasTitle,
          value: appAreasSummary(l10n, ref.watch(appAreasProvider)),
          onTap: () => showAppAreasSheet(context),
        ),
        if (connections.isNotEmpty)
          SettingsRow(
            icon: const AppIcon(name: 'link'),
            label: l10n.accountConnectionsRow,
            subtitle: connections.map((c) => c.label).join(', '),
            onTap: _showConnectionsSheet,
          ),
      ],
    );
  }

  /// Whether the server offers email + password sign-in. Assumed on until
  /// the server says otherwise, matching the login screen's fallback.
  bool get _passwordAuthEnabled =>
      ref.watch(oauthProvidersProvider).valueOrNull?.password ?? true;

  /// The account itself: its password, and its data (exports, what is
  /// shared with mitlist, deleting it).
  Widget _buildAccountSection(AppLocalizations l10n) {
    return SettingsSection(
      title: l10n.accountAccountSection,
      children: [
        if (_accountKnown && !_isGuest && _hasPassword && _passwordAuthEnabled)
          SettingsRow(
            icon: const AppIcon(name: 'key'),
            label: l10n.accountChangePasswordRow,
            onTap: _showPasswordSheet,
          ),
        if (_accountKnown &&
            (ref.watch(handoverOfferedProvider).valueOrNull ?? false))
          SettingsRow(
            icon: const AppIcon(name: 'devicePhoneMobile'),
            label: l10n.handoverTitle,
            subtitle: l10n.handoverRowValue(_name),
            onTap: () => context.pushNamed('handoverCode'),
          ),
        SettingsRow(
          icon: const AppIcon(name: 'shieldCheck'),
          label: l10n.accountYourDataRow,
          subtitle: l10n.accountYourDataRowValue,
          onTap: () => context.pushNamed('yourData'),
        ),
      ],
    );
  }

  /// Premium, the supporter pack, feedback and the app's details, behind one
  /// row; a premium household or a supporter is named on it.
  Widget _buildAboutSection(AppLocalizations l10n) {
    final billing = ref.watch(billingStatusProvider).valueOrNull;
    final version = ref.watch(appVersionProvider).valueOrNull;
    final String? value;
    if (billing != null && billing.enabled && billing.subscription != null) {
      value = l10n.billingAccountCardTitle;
    } else {
      value = version;
    }
    return SettingsSection(
      children: [
        SettingsRow(
          icon: const AppIcon(name: 'informationCircle'),
          label: l10n.accountAboutSupportRow,
          value: value,
          onTap: () => context.pushNamed('about'),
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
    // Left, renamed or joined from here or elsewhere while this page is open.
    ref.listen(cachedGroupsProvider, (_, next) {
      final households = next.valueOrNull;
      if (households != null) setState(() => _households = households);
    });
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.accountAppBarTitle,
        showStandardActions: false,
        // This screen lives outside the tab shell, so a fresh page load —
        // Polar's success URL, the OAuth callback, a bookmark — has nothing
        // to pop and no tabs either. Give it a way home.
        // Asked of this page's own route: the router also counts a page on
        // top, and this one is not built again when that is closed (household
        // settings reloaded, then Back, left You with no way out).
        leading: GoRouter.maybeOf(context) == null ||
                (ModalRoute.canPopOf(context) ?? true)
            ? null
            : IconButton(
                icon: const Icon(Icons.home_outlined),
                tooltip: l10n.navHome,
                onPressed: () => context.go('/home'),
              ),
      ),
      body: AppRefresh(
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
            if (_isLoading)
              _buildSkeletonProfileCard()
            else
              _buildProfileCard(),
            const SizedBox(height: MitlistSpacing.md),
            // Only what needs the person's attention sits above their
            // household: finishing sign-up.
            _buildPendingVerificationCard(),
            _buildGuestRow(l10n),
            if (_households.isNotEmpty) ...[
              _buildHouseholdSection(l10n),
              const SizedBox(height: MitlistSpacing.md),
            ],
            // Households left with money still in them (D-82).
            const FormerHouseholdsCard(),
            _buildPreferencesSection(l10n),
            const SizedBox(height: MitlistSpacing.md),
            _buildAccountSection(l10n),
            const SizedBox(height: MitlistSpacing.md),
            _buildAboutSection(l10n),
            const SizedBox(height: MitlistSpacing.lg),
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
    return AppTap(
      ink: true,
      label: value == null ? label : '$label, $value',
      onTap: onTap,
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
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                ],
              ),
            ),
            // A switch takes its own width, at the row's end. A value is
            // flexible, so a long one (a language, large text) shares the
            // row instead of pushing past its edge.
            if (trailing case final Switch toggle)
              toggle
            else if (trailing != null)
              Flexible(child: trailing!)
            else if (onTap != null)
              AppIcon(
                  name: 'chevronRight',
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}
