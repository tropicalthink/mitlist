import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../services/server_status_service.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../utils/format_number.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/settings_list.dart';
import '../../widgets/skeleton.dart';

/// How a self-hosted server is doing, for the person who runs it
/// (/you/server, from About): what `./mitlist doctor` says, in their
/// language, and a button for a backup. What needs them comes first, each
/// line with the one thing to do.
class ServerScreen extends ConsumerStatefulWidget {
  const ServerScreen({super.key});

  @override
  ConsumerState<ServerScreen> createState() => _ServerScreenState();
}

class _ServerScreenState extends ConsumerState<ServerScreen> {
  List<ServerCheck>? _checks;
  bool _failed = false;
  bool _starting = false;
  Timer? _again;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _again?.cancel();
    super.dispose();
  }

  Future<void> _load({bool fresh = false}) async {
    try {
      final checks =
          await ref.read(serverStatusServiceProvider).status(fresh: fresh);
      if (!mounted) return;
      setState(() {
        _checks = checks ?? const [];
        _failed = checks == null;
      });
      // A backup takes seconds to minutes: the line follows it by itself.
      _again?.cancel();
      if (_running) {
        _again = Timer(const Duration(seconds: 3), () => _load(fresh: true));
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  ServerCheck? _check(String id) =>
      _checks?.where((c) => c.id == id).firstOrNull;

  bool get _running => _check('backup')?.code == 'running';

  Future<void> _backUp() async {
    final l10n = AppLocalizations.of(context)!;
    setState(() => _starting = true);
    try {
      await ref.read(serverStatusServiceProvider).backUp();
      if (!mounted) return;
      AppToast.success(context, l10n.serverBackupStarted);
      await _load(fresh: true);
    } catch (_) {
      if (mounted) AppToast.error(context, l10n.serverBackupRefused);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.serverStatusTitle,
        showStandardActions: false,
      ),
      body: RefreshIndicator(
        color: Theme.of(context).colorScheme.primary,
        onRefresh: () => _load(fresh: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(MitlistSpacing.md),
          children: _failed && (_checks?.isEmpty ?? true)
              ? [
                  const SizedBox(height: MitlistSpacing.xl),
                  AppEmptyState(
                    title: l10n.serverStatusFailed,
                    action: AppButton(
                      text: l10n.commonRetry,
                      onPressed: () {
                        setState(() => _failed = false);
                        unawaited(_load());
                      },
                    ),
                  ),
                ]
              : _checks == null
                  ? const [
                      AppSkeleton(height: 28, width: 200),
                      SizedBox(height: MitlistSpacing.lg),
                      AppSkeleton(height: 420, width: double.infinity),
                    ]
                  : _body(context, l10n, _checks!),
        ),
      ),
    );
  }

  List<Widget> _body(
      BuildContext context, AppLocalizations l10n, List<ServerCheck> checks) {
    final theme = Theme.of(context);
    final needs = [
      for (final c in checks)
        if (c.needsYou) c
    ];
    final rest = [
      for (final c in checks)
        if (!c.needsYou) c
    ];
    return [
      Text(
        needs.isEmpty
            ? l10n.serverStatusAllWell
            : l10n.serverStatusToLookAt(needs.length),
        style: theme.textTheme.titleLarge,
      ),
      const SizedBox(height: MitlistSpacing.xs),
      Text(
        l10n.serverStatusOnlyYou,
        style: theme.textTheme.bodyMedium
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
      const SizedBox(height: MitlistSpacing.lg),
      if (needs.isNotEmpty) ...[
        SettingsSection(children: [for (final c in needs) _CheckRow(c)]),
        const SizedBox(height: MitlistSpacing.lg),
      ],
      SettingsSection(children: [for (final c in rest) _CheckRow(c)]),
      if (_check('backup') case final backup? when backup.code != 'off') ...[
        const SizedBox(height: MitlistSpacing.lg),
        AppButton(
          text: l10n.serverBackupNow,
          variant: AppButtonVariant.outline,
          color: AppButtonColor.neutral,
          isLoading: _starting || _running,
          onPressed: _starting || _running ? null : _backUp,
        ),
      ],
    ];
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow(this.check);

  final ServerCheck check;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final line = serverCheckLine(context, l10n, check);
    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: MitlistSpacing.md,
          vertical: MitlistSpacing.space3,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: switch (check.state) {
                'ok' => AppIcon(name: 'checkCircle', color: scheme.tertiary),
                'fail' =>
                  AppIcon(name: 'exclamationTriangle', color: scheme.error),
                'warn' => AppIcon(
                    name: 'exclamationTriangle',
                    color: MitlistTones.of(context).primaryText),
                _ => AppIcon(
                    name: 'informationCircle', color: scheme.onSurfaceVariant),
              },
            ),
            const SizedBox(width: MitlistSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(serverCheckTitle(l10n, check.id),
                      style: theme.textTheme.bodyMedium),
                  Text(
                    line,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A check's name. An id from a newer server reads as it is.
String serverCheckTitle(AppLocalizations l10n, String id) => switch (id) {
      'address' => l10n.serverCheckAddress,
      'https' => l10n.serverCheckHttps,
      'live' => l10n.serverCheckLive,
      'database' => l10n.serverCheckDatabase,
      'storage' => l10n.serverCheckStorage,
      'backup' => l10n.serverCheckBackup,
      'version' => l10n.serverCheckVersion,
      'clock' => l10n.serverCheckClock,
      'mail' => l10n.serverCheckMail,
      'phone_push' => l10n.serverCheckPhonePush,
      'web_push' => l10n.serverCheckWebPush,
      'signup' => l10n.serverCheckSignup,
      'signin' => l10n.serverCheckSignin,
      'people' => l10n.serverCheckPeople,
      'jobs' => l10n.serverCheckJobs,
      'helpers' => l10n.serverCheckHelpers,
      _ => id,
    };

/// What the check found and, where something is wrong, what to do. The codes
/// are the server's (backend/internal/selfhost/checks.go).
String serverCheckLine(
    BuildContext context, AppLocalizations l10n, ServerCheck c) {
  final d = c.data;
  String text(String key) => '${d[key] ?? ''}';
  int number(String key) => (d[key] as num?)?.toInt() ?? 0;
  String size(String key) => formatBytes(number(key), locale: l10n.localeName);
  String when() {
    final at = DateTime.tryParse(text('at'))?.toLocal();
    if (at == null) return '';
    final m = MaterialLocalizations.of(context);
    return '${m.formatMediumDate(at)}, '
        '${m.formatTimeOfDay(TimeOfDay.fromDateTime(at))}';
  }

  // Why something has not been working (backend/internal/watch, Kind).
  String why() => switch (d['why']) {
        'credentials' => l10n.serverWhyKey,
        'permission' || 'paused' => l10n.serverWhyAccount,
        'quota' => l10n.serverWhyLimit,
        'unreachable' => l10n.serverWhySilent,
        _ => l10n.serverWhyDoctor,
      };

  return switch ((c.id, c.code)) {
    ('address', 'ok') => l10n.serverAddressOk(text('url')),
    ('address', 'unreachable') => l10n.serverAddressUnreachable(text('url')),
    ('address', 'other_server') => l10n.serverAddressOther(text('url')),
    ('https', 'none') => l10n.serverHttpsNone,
    ('https', 'bad') => l10n.serverHttpsBad,
    ('https', 'soon') => l10n.serverHttpsSoon(number('days')),
    ('live', 'ok') => l10n.serverLiveOk,
    ('live', 'buffered') => l10n.serverLiveBuffered,
    ('database', 'ok') => l10n.serverDatabaseOk(size('bytes')),
    ('database', 'down') => l10n.serverDatabaseDown,
    ('storage', 'ok') => l10n.serverStorageOk(size('free_bytes')),
    ('storage', 'low' || 'full') => l10n.serverStorageLow(size('free_bytes')),
    ('storage', 's3') => l10n.serverStorageS3,
    ('storage', 'off' || 'unwritable') => l10n.serverStorageOff,
    ('backup', 'ok') => l10n.serverBackupOk(when(), size('bytes')),
    ('backup', 'running') => l10n.serverBackupRunning,
    ('backup', 'none') => l10n.serverBackupNone,
    ('backup', 'old') => l10n.serverBackupOld(when()),
    ('backup', 'failed') => l10n.serverBackupFailed,
    ('backup', 'off') => l10n.serverBackupOff,
    ('version', 'current') => l10n.serverVersionCurrent(text('version')),
    ('version', 'newer') =>
      l10n.serverVersionNewer(text('version'), text('latest')),
    ('version', _) => text('version'),
    ('clock', 'wrong') => l10n.serverClockWrong(number('minutes')),
    ('mail', 'off') => l10n.serverMailOff,
    ('mail', 'failed') => l10n.serverMailFailed,
    ('phone_push', 'off') => l10n.serverPhonePushOff,
    ('phone_push', 'relay_down') => l10n.serverPhonePushDown,
    ('web_push', 'needs_https') => l10n.serverNeedsHttps,
    ('mail', 'not_sending') => l10n.serverMailDown(when(), why()),
    ('phone_push' || 'web_push', 'not_arriving') =>
      l10n.serverPushDown(when(), why()),
    ('storage', 'not_saving') => l10n.serverStorageDown(when(), why()),
    ('signin', 'google') => l10n.serverSigninDown('Google', when(), why()),
    ('signin', 'apple') => l10n.serverSigninDown('Apple', when(), why()),
    ('people', 'guests') => l10n.serverPeopleGuests(when()),
    ('people', 'signin') => l10n.serverPeopleSignin(when()),
    ('people', 'codes') => l10n.serverPeopleCodes(when()),
    ('people', 'photos') => l10n.serverPeoplePhotos(when()),
    ('people', 'pushes') => l10n.serverPeoplePushes(when()),
    ('jobs', _) => l10n.serverJobFailing(text('job'), when()),
    ('helpers', 'guest_check') => l10n.serverHelperGuestCheck(when(), why()),
    ('helpers', 'recipes') => l10n.serverHelperRecipes(when(), why()),
    ('helpers', 'rates') => l10n.serverHelperRates(when(), why()),
    ('helpers', 'reports') => l10n.serverHelperReports(when(), why()),
    ('helpers', 'widgets') => l10n.serverHelperWidgets(when(), why()),
    ('signup', 'open') => l10n.serverSignupOpen,
    ('signup', 'invite') => l10n.serverSignupInvite,
    ('signup', 'closed') => l10n.serverSignupClosed,
    _ => switch (c.state) {
        'ok' => l10n.serverCheckOn,
        'off' => l10n.serverCheckOff,
        _ => l10n.serverCheckUnknown,
      },
  };
}
