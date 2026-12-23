import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/notification_models.dart';
import '../../providers/account_provider.dart';
import '../../providers/auth_provider.dart' show authServiceProviderAsync;
import '../../providers/group_provider.dart';
import '../../providers/notification_provider.dart';
import '../../providers/oauth_provider.dart';
import '../../services/api_client.dart' show dioProvider;
import '../../services/push_permission.dart';
import '../../services/push_prompt_gate.dart';
import '../../services/response_cache_interceptor.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../widgets/alert.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/skeleton.dart';
import '../../l10n/app_localizations.dart';

class NotificationPreferencesScreen extends ConsumerStatefulWidget {
  const NotificationPreferencesScreen({super.key, this.browserCannot});

  /// Overrides [PushPermission.browserCannot] in tests.
  final bool? browserCannot;

  @override
  ConsumerState<NotificationPreferencesScreen> createState() =>
      _NotificationPreferencesScreenState();
}

class _NotificationPreferencesScreenState
    extends ConsumerState<NotificationPreferencesScreen> {
  bool _isLoading = true;
  bool _hasHousehold = true;
  String? _error;
  List<NotificationPreferenceModel> _preferences = [];
  Map<String, String> _groupNames = {};
  final Map<String, bool> _savingKeys = {};

  /// False when the OS will not show notifications for mitlist on this
  /// device, in which case the per-household toggles below are moot and a
  /// card at the top offers to turn them on.
  late bool _deviceCanNotify = !_browserCannot;
  late final bool _browserCannot =
      widget.browserCannot ?? PushPermission.browserCannot;
  bool _requestingDevicePermission = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _load();
        _loadDevicePermission();
      }
    });
  }

  Future<void> _loadDevicePermission() async {
    if (!PushPermission.isSupported) return;
    final granted = await PushPermission.isGranted();
    if (!mounted) return;
    setState(() => _deviceCanNotify = granted);
  }

  Future<void> _enableDeviceNotifications() async {
    final l10n = AppLocalizations.of(context)!;
    setState(() => _requestingDevicePermission = true);
    final outcome = await PushPermission.request(ref.read(dioProvider));
    // Answering here is answering the first-action offer as well.
    await PushPromptStore.markDecided();
    if (!mounted) return;
    setState(() {
      _requestingDevicePermission = false;
      _deviceCanNotify = outcome == PushPermissionOutcome.granted;
    });
    if (outcome == PushPermissionOutcome.denied) {
      AppToast.info(
        context,
        kIsWeb ? l10n.pushPromptDeniedHintBrowser : l10n.pushPromptDeniedHint,
      );
    }
  }

  Widget _buildDeviceOffCard() {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIcon(
                  name: 'bellOutline',
                  size: 22,
                  color: MitlistTones.of(context).primaryText,
                ),
                const SizedBox(width: MitlistSpacing.sm),
                Expanded(
                  child: Text(
                    l10n.notifPrefDeviceOffTitle,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: MitlistSpacing.sm),
            Text(
              _browserCannot
                  ? l10n.notifPrefBrowserCannot
                  : l10n.notifPrefDeviceOffBody,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (!_browserCannot) ...[
              const SizedBox(height: MitlistSpacing.md),
              AppButton(
                text: l10n.notifPrefDeviceOffAction,
                size: AppButtonSize.sm,
                isLoading: _requestingDevicePermission,
                onPressed: _requestingDevicePermission
                    ? null
                    : _enableDeviceNotifications,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _load() async {
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _isLoading = _preferences.isEmpty;
      _error = null;
    });

    try {
      final groups = await ref.read(cachedGroupsProvider.future);
      if (!mounted) return;
      if (groups.isEmpty) {
        setState(() {
          _hasHousehold = false;
          _isLoading = false;
        });
        return;
      }

      final notificationService =
          await ref.read(notificationServiceProviderAsync.future);
      final names = <String, String>{};
      for (final g in groups) {
        names[g.id] = g.name;
      }

      // Toggles still queued go back on top of whatever the server said.
      Future<List<NotificationPreferenceModel>> withPending(
          List<NotificationPreferenceModel> prefs) async {
        try {
          final account = await ref.read(accountRepositoryProvider.future);
          return await account.withPendingPreferences(prefs);
        } catch (_) {
          return prefs;
        }
      }

      // Last visit's answer paints at once; the server's replaces it.
      var liveLanded = false;
      unawaited(ResponseCacheInterceptor.savedOnly(
              () => notificationService.getPreferences())
          .then(withPending)
          .then((saved) {
        if (liveLanded || !mounted || _savingKeys.isNotEmpty) return;
        setState(() {
          _preferences = saved;
          _groupNames = names;
          _isLoading = false;
        });
      }).catchError((Object _) {}));

      // Offline this is the last answer the server gave (the response
      // cache).
      final List<NotificationPreferenceModel> prefs;
      try {
        prefs = await withPending(await notificationService.getPreferences());
      } finally {
        liveLanded = true;
      }
      if (!mounted) return;

      setState(() {
        _preferences = prefs;
        _groupNames = names;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (_preferences.isNotEmpty) {
        setState(() => _isLoading = false);
        AppToast.error(context, l10n.notifPrefFailedLoad);
        return;
      }
      setState(() {
        _error = l10n.notifPrefFailedLoad;
        _isLoading = false;
      });
    }
  }

  /// Queued offline-first: the switch keeps its new position at once and
  /// the outbox delivers it, so a toggle never fails for want of a network.
  Future<void> _toggle(String groupId, String field, bool value) async {
    final l10n = AppLocalizations.of(context)!;
    final key = '$groupId:$field';
    setState(() => _savingKeys[key] = true);

    try {
      final account = await ref.read(accountRepositoryProvider.future);
      final idx = _preferences.indexWhere((p) => p.groupId == groupId);
      if (idx < 0) {
        if (mounted) setState(() => _savingKeys.remove(key));
        return;
      }

      final pref = _preferences[idx];
      final updated = NotificationPreferenceModel(
        id: pref.id,
        userId: pref.userId,
        groupId: pref.groupId,
        // No switch: the server no longer sends Chore due soon (D-59).
        choreDue: pref.choreDue,
        choreDueDayOf: field == 'chore_due_day_of' ? value : pref.choreDueDayOf,
        listItemAdded: field == 'list_item_added' ? value : pref.listItemAdded,
        expenseCreated:
            field == 'expense_created' ? value : pref.expenseCreated,
        mealPlanChanged:
            field == 'meal_plan_changed' ? value : pref.mealPlanChanged,
        weeklyDigest: field == 'weekly_digest' ? value : pref.weeklyDigest,
        pinwallReminder:
            field == 'pinwall_reminder' ? value : pref.pinwallReminder,
        pushEnabled: field == 'push_enabled' ? value : pref.pushEnabled,
        emailEnabled: field == 'email_enabled' ? value : pref.emailEnabled,
      );

      await account.queueNotificationPreference(updated);
      if (!mounted) return;
      setState(() {
        _preferences[idx] = updated;
        _savingKeys.remove(key);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _savingKeys.remove(key));
      AppToast.error(context, l10n.notifPrefFailedSave);
    }
  }

  Widget _buildPreferenceCard(NotificationPreferenceModel pref) {
    final l10n = AppLocalizations.of(context)!;
    final groupName = _groupNames[pref.groupId] ?? l10n.notifPrefGroupName;
    final cardSaving =
        _savingKeys.keys.any((key) => key.startsWith('${pref.groupId}:'));
    // A server with no email provider (a self-host without mail) sends no
    // email, so its switch would do nothing. An older server that does not
    // say keeps it, as before.
    final emailOn =
        ref.watch(serverFeaturesProvider).valueOrNull?.email ?? true;

    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_groupNames.length > 1)
              Padding(
                padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
                child: Semantics(
                  header: true,
                  child: Text(
                    groupName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
            _PrefGroupLabel(l10n.notifPrefSectionHow),
            _ToggleRow(
              label: l10n.notifPrefPushNotifications,
              value: pref.pushEnabled,
              saving: _savingKeys['${pref.groupId}:push_enabled'] == true,
              onChanged: cardSaving
                  ? null
                  : (v) => _toggle(pref.groupId, 'push_enabled', v),
            ),
            if (emailOn)
              _ToggleRow(
                label: l10n.notifPrefEmailNotifications,
                subtitle: l10n.notifPrefEmailNotificationsDesc,
                value: pref.emailEnabled,
                saving: _savingKeys['${pref.groupId}:email_enabled'] == true,
                onChanged: cardSaving
                    ? null
                    : (v) => _toggle(pref.groupId, 'email_enabled', v),
              ),
            // With no way to reach the person, what about is moot: it
            // waits until push or email is on.
            if (pref.pushEnabled || (emailOn && pref.emailEnabled)) ...[
              const SizedBox(height: MitlistSpacing.sm),
              Divider(color: Theme.of(context).colorScheme.outlineVariant),
              const SizedBox(height: MitlistSpacing.sm),
              _PrefGroupLabel(l10n.notifPrefSectionWhat),
              _ToggleRow(
                label: l10n.notifPrefChoreDueDayOf,
                value: pref.choreDueDayOf,
                saving: _savingKeys['${pref.groupId}:chore_due_day_of'] == true,
                onChanged: cardSaving
                    ? null
                    : (v) => _toggle(pref.groupId, 'chore_due_day_of', v),
              ),
              _ToggleRow(
                label: l10n.notifPrefListItemAdded,
                value: pref.listItemAdded,
                saving: _savingKeys['${pref.groupId}:list_item_added'] == true,
                onChanged: cardSaving
                    ? null
                    : (v) => _toggle(pref.groupId, 'list_item_added', v),
              ),
              _ToggleRow(
                label: l10n.notifPrefExpenseCreated,
                subtitle: l10n.notifPrefExpenseCreatedDesc,
                value: pref.expenseCreated,
                saving: _savingKeys['${pref.groupId}:expense_created'] == true,
                onChanged: cardSaving
                    ? null
                    : (v) => _toggle(pref.groupId, 'expense_created', v),
              ),
              _ToggleRow(
                label: l10n.notifPrefMealPlanChanged,
                value: pref.mealPlanChanged,
                saving:
                    _savingKeys['${pref.groupId}:meal_plan_changed'] == true,
                onChanged: cardSaving
                    ? null
                    : (v) => _toggle(pref.groupId, 'meal_plan_changed', v),
              ),
              _ToggleRow(
                label: l10n.notifPrefWeeklyDigest,
                value: pref.weeklyDigest,
                saving: _savingKeys['${pref.groupId}:weekly_digest'] == true,
                onChanged: cardSaving
                    ? null
                    : (v) => _toggle(pref.groupId, 'weekly_digest', v),
              ),
              _ToggleRow(
                label: l10n.notifPrefPinwallReminders,
                subtitle: l10n.notifPrefPinwallRemindersDesc,
                value: pref.pinwallReminder,
                saving: _savingKeys['${pref.groupId}:pinwall_reminder'] == true,
                onChanged: cardSaving
                    ? null
                    : (v) => _toggle(pref.groupId, 'pinwall_reminder', v),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.notifPrefAppBarTitle,
        showStandardActions: false,
        leading: IconButton(
          icon: const AppIcon(name: 'arrowLeft'),
          tooltip: l10n.commonBack,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: _isLoading
          ? ListView(
              padding: const EdgeInsets.all(MitlistSpacing.md),
              children: List.generate(
                  3,
                  (_) => Padding(
                        padding:
                            const EdgeInsets.only(bottom: MitlistSpacing.md),
                        child: AppCard(
                          padding: AppCardPadding.md,
                          child: const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AppSkeleton(width: 120, height: 16),
                              SizedBox(height: MitlistSpacing.md),
                              AppSkeleton(width: double.infinity, height: 24),
                              SizedBox(height: MitlistSpacing.sm),
                              AppSkeleton(width: double.infinity, height: 24),
                              SizedBox(height: MitlistSpacing.sm),
                              AppSkeleton(width: double.infinity, height: 24),
                            ],
                          ),
                        ),
                      )),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(MitlistSpacing.md),
                children: [
                  if (_error != null) ...[
                    AppAlert(type: AppAlertType.error, message: _error!),
                    const SizedBox(height: MitlistSpacing.md),
                    AppButton(
                      text: l10n.commonRetry,
                      onPressed: _load,
                    ),
                    const SizedBox(height: MitlistSpacing.md),
                  ],
                  if (!_hasHousehold) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: MitlistSpacing.xl),
                      child: AppEmptyState(
                        title: l10n.commonNoHousehold,
                        description: l10n.notifPrefNoHouseholdDesc,
                        action: AppButton(
                          text: l10n.commonGoToHouseholds,
                          onPressed: () => context.goNamed('groupsList'),
                        ),
                      ),
                    ),
                  ] else if (_preferences.isNotEmpty) ...[
                    if (!_deviceCanNotify) _buildDeviceOffCard(),
                    ..._preferences.map(_buildPreferenceCard),
                  ] else
                    AppEmptyState(
                      title: l10n.notifPrefNoPreferences,
                      description: l10n.notifPrefNoPreferencesDesc,
                    ),
                  // The account's own email, whatever the households say.
                  const _TipsEmailCard(),
                ],
              ),
            ),
    );
  }
}

/// Tips by email: a few emails in the person's first weeks, for the account
/// rather than a household, so one card under the households'. Guests have
/// no address, so they see none. Queued offline-first, like a rename.
class _TipsEmailCard extends ConsumerStatefulWidget {
  const _TipsEmailCard();

  @override
  ConsumerState<_TipsEmailCard> createState() => _TipsEmailCardState();
}

class _TipsEmailCardState extends ConsumerState<_TipsEmailCard> {
  bool? _enabled;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final auth = await ref.read(authServiceProviderAsync.future);
      var me = auth.cachedMe ?? await auth.getMe();
      // A change still queued offline is newer than the saved profile.
      final account = await ref.read(accountRepositoryProvider.future);
      me = await account.withPendingProfile(me);
      if (!mounted || me.isGuest) return;
      setState(() => _enabled = me.tipsEmailsEnabled);
    } catch (_) {
      // Without the profile there is nothing to show the switch from.
    }
  }

  Future<void> _set(bool enabled) async {
    final previous = _enabled;
    if (_busy || previous == null) return;
    // Flip first so the switch answers the tap; roll back if it fails.
    setState(() {
      _busy = true;
      _enabled = enabled;
    });
    try {
      final account = await ref.read(accountRepositoryProvider.future);
      await account.queueProfileUpdate(tipsEmailsEnabled: enabled);
    } catch (_) {
      if (!mounted) return;
      setState(() => _enabled = previous);
      AppToast.error(
          context, AppLocalizations.of(context)!.notifPrefFailedSave);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _enabled;
    if (enabled == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.only(top: MitlistSpacing.md),
      child: AppCard(
        padding: AppCardPadding.md,
        child: _ToggleRow(
          label: l10n.accountTipsEmailsTitle,
          subtitle: l10n.accountTipsEmailsDescription,
          value: enabled,
          saving: false,
          onChanged: _busy ? null : _set,
        ),
      ),
    );
  }
}

/// One switch: its label, and a line under it only where the label alone
/// would not say what it covers.
class _ToggleRow extends StatelessWidget {
  final String label;
  final String? subtitle;
  final bool value;
  final bool saving;
  final ValueChanged<bool>? onChanged;

  const _ToggleRow({
    required this.label,
    this.subtitle,
    required this.value,
    required this.saving,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final toggle = onChanged;
    return AppTap(
      ink: true,
      onTap: saving || toggle == null ? null : () => toggle(!value),
      toggled: value,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: MitlistSpacing.space14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge,
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: MitlistSpacing.sm),
              if (saving)
                Padding(
                  padding: const EdgeInsets.all(MitlistSpacing.sm),
                  child: SizedBox(
                    width: MitlistSpacing.space4,
                    height: MitlistSpacing.space4,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor:
                          AlwaysStoppedAnimation(theme.colorScheme.primary),
                    ),
                  ),
                )
              else
                // Part of the row, which works it.
                ExcludeFocus(
                  child: ExcludeSemantics(
                    child: Switch.adaptive(
                      value: value,
                      onChanged: onChanged,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The small heading over a group of switches: how to reach you, or what
/// about.
class _PrefGroupLabel extends StatelessWidget {
  const _PrefGroupLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      header: true,
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
