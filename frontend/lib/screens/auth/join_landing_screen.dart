import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/app_localizations.dart';
import '../../models/group_models.dart';
import '../../providers/group_provider.dart';
import '../../utils/haptics.dart';
import '../../utils/open_joined_household.dart';
import '../../router.dart' show currentGroupIdProvider, resetLastShellTab;
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../utils/friendly_error.dart';
import '../../utils/hub_helpers.dart' show avatarInitials;
import '../../utils/open_in_app.dart';
import '../../utils/server_link.dart';
import '../../widgets/alert.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../services/api_error_mapper.dart' show isUnknownInvite;
import '../../services/product_events.dart';
import '../../services/prompt_budget.dart';
import '../../utils/silent_failure.dart';
import '../../widgets/spinner.dart';

enum _Phase { loading, idle, joining, success }

/// Full-screen accept/decline page for an invite link
/// (`mitlist:///join/<code>` or `https://app.mitlist.me/join/<code>`).
///
/// Looks the code up first so the recipient sees *which* household they are
/// being asked into and how big it is, then lets them accept or decline. On
/// success the joined group becomes the current group, the page shows who is
/// already there, and "Open {household}" heads home.
class JoinLandingScreen extends ConsumerStatefulWidget {
  const JoinLandingScreen({
    super.key,
    required this.code,
    this.autoAccept = false,
  });

  final String code;

  /// The person already said yes on the way in (they signed up, signed in or
  /// joined as a guest from this invite), so the page joins at once instead
  /// of asking again. A link opened while signed in still asks.
  final bool autoAccept;

  @override
  ConsumerState<JoinLandingScreen> createState() => _JoinLandingScreenState();
}

class _JoinLandingScreenState extends ConsumerState<JoinLandingScreen> {
  _Phase _phase = _Phase.loading;
  InvitePreview? _preview;
  String? _previewError;
  String? _joinError;
  Group? _joinedGroup;

  /// The server knows no such invite: read as one that has expired.
  bool _unknown = false;

  /// Joining because of [JoinLandingScreen.autoAccept], not a tap here.
  bool _onTheWayIn = false;

  /// The household's current members, shown once joined. Empty until the
  /// roster answers, and for good if it does not.
  List<GroupMemberProfile> _members = const [];

  AppLocalizations get l10n => AppLocalizations.of(context)!;

  String get _code => widget.code.trim().toUpperCase();

  @override
  void initState() {
    super.initState();
    unawaited(_loadPreview());
  }

  Future<void> _loadPreview() async {
    try {
      final svc = await ref.read(groupServiceProviderAsync.future);
      final preview = await svc.previewInvite(_code);
      if (!mounted) return;
      final joinsNow =
          widget.autoAccept && preview.status == InviteStatus.valid;
      _preview = preview;
      _previewError = null;
      _phase = _Phase.idle;
      _onTheWayIn = joinsNow;
      // Joining draws its own frame: none with the buttons before it.
      if (!joinsNow) setState(() {});
      if (joinsNow) await _accept();
    } catch (e) {
      if (!mounted) return;
      // The lookup is a courtesy; joining is still the authoritative check,
      // so a failed preview degrades to the code-only page rather than a
      // dead end.
      setState(() {
        _unknown = isUnknownInvite(e);
        _previewError = _unknown ? null : friendlyErrorMessage(e, l10n);
        _phase = _Phase.idle;
      });
    }
  }

  Future<void> _accept() async {
    if (_phase != _Phase.idle) return;
    setState(() {
      _phase = _Phase.joining;
      _joinError = null;
    });
    try {
      final svc = await ref.read(groupServiceProviderAsync.future);
      final group = await svc.joinGroup(JoinGroupRequest(code: _code));
      ProductEvents.instance.householdStarted(
        ProductEventName.householdJoined,
        group.id,
        source: 'link',
      );
      if (!mounted) return;
      ref.read(promptBudgetProvider).markFirstRun();
      // Into the list they were invited to (D-79): the household's newest
      // open list, not Home. Seeds the household cache first: the hub decides
      // "no household, go to setup" from it. A household without a list yet
      // shows who is there and opens Home.
      final landing = await landingAfterJoin(ref, group);
      if (!mounted) return;
      if (landing != null) {
        unawaited(Haptics.success());
        context.go(landing);
        return;
      }
      setState(() {
        _phase = _Phase.success;
        _joinedGroup = group;
      });
      unawaited(_loadMembers(group.id));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.idle;
        _onTheWayIn = false;
        _joinError = friendlyErrorMessage(e, l10n);
      });
    }
  }

  /// Who is already in the household, for the welcome once joined. Best
  /// effort: the page reads fine without it.
  Future<void> _loadMembers(String groupId) async {
    try {
      final svc = await ref.read(groupServiceProviderAsync.future);
      final members = await svc.listMembers(groupId);
      if (!mounted) return;
      setState(() => _members = [
            for (final m in members)
              if (m.isActive) m,
          ]);
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  /// Into the household, on Home: the shell otherwise reopens whichever tab
  /// the last session ended on, and the new member's checklist is on Home.
  Future<void> _openHousehold() async {
    await resetLastShellTab();
    if (!mounted) return;
    context.goNamed('home');
  }

  void _decline() => context.goNamed('home');

  /// The browser is where the invite lands when the phone has not claimed
  /// the https link for the app; this is the one-tap hop back into it.
  Future<void> _openInApp() => launchUrl(
        openInAppUri(
          inAppPath('/join/$_code'),
          isAndroid: isAndroidBrowser,
          fallbackUrl: Uri.base,
        ),
        webOnlyWindowName: '_self',
      );

  void _openExistingHousehold() {
    final preview = _preview;
    if (preview != null) {
      unawaited(ref.read(currentGroupIdProvider.notifier).set(preview.groupId));
    }
    context.goNamed('home');
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: MitlistAppBar(
        showStandardActions: false,
        title: const SizedBox.shrink(),
        leading: IconButton(
          icon: const AppIcon(name: 'xMark'),
          onPressed: _decline,
          tooltip: l10n.commonDismiss,
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(MitlistSpacing.md),
          child: AnimatedSwitcher(
            duration:
                MitlistAnimations.resolve(context, MitlistAnimations.medium),
            child: switch (_phase) {
              _Phase.loading => _buildLoading(textTheme, colorScheme),
              // They said yes on the page before: nothing to read or press on
              // the way in, so one quiet screen until the list opens.
              _Phase.joining when _onTheWayIn =>
                _buildLoading(textTheme, colorScheme),
              _Phase.success => _buildSuccess(textTheme, colorScheme),
              _ => _buildEntry(textTheme, colorScheme),
            },
          ),
        ),
      ),
    );
  }

  Widget _buildLoading(TextTheme textTheme, ColorScheme colorScheme) {
    return KeyedSubtree(
      key: const ValueKey('loading'),
      child: Center(
          child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(
            width: 32,
            height: 32,
            child: AppSpinner(size: AppSpinnerSize.lg),
          ),
          const SizedBox(height: MitlistSpacing.md),
          Text(
            widget.autoAccept
                ? l10n.authJoinJoining
                : l10n.authJoinCheckingInvite,
            style: textTheme.bodyLarge?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      )),
    );
  }

  Widget _buildEntry(TextTheme textTheme, ColorScheme colorScheme) {
    final isJoining = _phase == _Phase.joining;
    final preview = _preview;
    final status = preview?.status;
    final alreadyMember = status == InviteStatus.alreadyMember;
    final dead = _unknown || status == InviteStatus.expired;

    return KeyedSubtree(
      key: const ValueKey('entry'),
      child: SingleChildScrollView(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.authJoinTitle,
              style: textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: MitlistSpacing.lg),
            if (preview != null) ...[
              _HouseholdCard(preview: preview),
              const SizedBox(height: MitlistSpacing.md),
            ],
            _CodeLine(code: _code),
            const SizedBox(height: MitlistSpacing.xl),
            if (alreadyMember)
              AppAlert(
                type: AppAlertType.info,
                message: l10n.authJoinAlreadyMember(preview!.groupName),
              )
            else if (dead)
              AppAlert(
                type: AppAlertType.warning,
                message: l10n.authJoinExpired,
              )
            else if (_previewError != null)
              AppAlert(
                type: AppAlertType.warning,
                message: '${l10n.authJoinCouldNotLoad}\n$_previewError',
              ),
            if (alreadyMember || dead || _previewError != null)
              const SizedBox(height: MitlistSpacing.md),
            if (_joinError != null) ...[
              AppAlert(
                type: AppAlertType.error,
                message: l10n.authJoinErrorWithHint(_joinError!),
              ),
              const SizedBox(height: MitlistSpacing.md),
            ],
            if (alreadyMember)
              AppButton(
                variant: AppButtonVariant.solid,
                color: AppButtonColor.primary,
                size: AppButtonSize.lg,
                text: l10n.authJoinGoToHousehold,
                onPressed: _openExistingHousehold,
              )
            else if (dead)
              AppButton(
                variant: AppButtonVariant.outline,
                color: AppButtonColor.neutral,
                size: AppButtonSize.lg,
                text: l10n.commonDismiss,
                onPressed: _decline,
              )
            else ...[
              AppButton(
                variant: AppButtonVariant.solid,
                color: AppButtonColor.primary,
                size: AppButtonSize.lg,
                text: isJoining ? l10n.authJoinJoining : l10n.authJoinAccept,
                isLoading: isJoining,
                onPressed: isJoining ? null : _accept,
              ),
              const SizedBox(height: MitlistSpacing.sm),
              AppButton(
                variant: AppButtonVariant.outline,
                color: AppButtonColor.neutral,
                size: AppButtonSize.lg,
                text: l10n.authJoinDecline,
                onPressed: isJoining ? null : _decline,
              ),
              // Signed in on a phone browser: the household belongs in the
              // app, so offer the hop before they accept in a tab.
              if (isMobileBrowser) ...[
                const SizedBox(height: MitlistSpacing.sm),
                AppButton(
                  variant: AppButtonVariant.outline,
                  color: AppButtonColor.primary,
                  size: AppButtonSize.lg,
                  text: l10n.openInAppButton,
                  icon: const AppIcon(name: 'openInNew'),
                  onPressed: isJoining ? null : _openInApp,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSuccess(TextTheme textTheme, ColorScheme colorScheme) {
    final group = _joinedGroup;
    if (group == null) return _buildEntry(textTheme, colorScheme);

    return KeyedSubtree(
      key: const ValueKey('success'),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppIcon(
            name: 'checkCircle',
            size: 72,
            color: MitlistTones.of(context).primaryText,
          ),
          const SizedBox(height: MitlistSpacing.md),
          Text(
            group.name,
            style: textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
            ),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: MitlistSpacing.xs),
          Text(
            l10n.authJoinYoureIn,
            style: textTheme.bodyLarge?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          if (_members.isNotEmpty) ...[
            const SizedBox(height: MitlistSpacing.lg),
            _MemberCircles(members: _members),
          ],
          const SizedBox(height: MitlistSpacing.xl),
          AppButton(
            variant: AppButtonVariant.solid,
            size: AppButtonSize.lg,
            text: l10n.joinLandingOpen(group.name),
            onPressed: _openHousehold,
          ),
        ],
      ),
    );
  }
}

/// The household the code opens: name front and centre, size underneath.
class _HouseholdCard extends StatelessWidget {
  const _HouseholdCard({required this.preview});

  final InvitePreview preview;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(MitlistSpacing.md),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          Text(
            l10n.authJoinInvitedTo,
            style: textTheme.labelLarge?.copyWith(
              color: colorScheme.onSurfaceVariant,
              letterSpacing: 0.4,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: MitlistSpacing.sm),
          Text(
            preview.groupName,
            style: textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: MitlistSpacing.xs),
          Text(
            l10n.authJoinMemberCount(preview.memberCount),
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

/// The people already in the household, as initials: up to five, then "+N".
/// Screen readers hear every name.
class _MemberCircles extends StatelessWidget {
  const _MemberCircles({required this.members});

  final List<GroupMemberProfile> members;

  static const int _maxShown = 5;
  static const double _size = MitlistSpacing.xl + MitlistSpacing.sm;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final shown = members.take(_maxShown).toList();
    final extra = members.length - shown.length;

    Widget circle(String label, {bool more = false}) => Container(
          width: _size,
          height: _size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: more
                ? colorScheme.surfaceContainerHigh
                : colorScheme.primaryContainer,
            border: Border.all(color: colorScheme.outline),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: textTheme.labelMedium?.copyWith(
              color: more
                  ? colorScheme.onSurfaceVariant
                  : colorScheme.onPrimaryContainer,
              fontWeight: FontWeight.w600,
            ),
          ),
        );

    return Semantics(
      label: members.map((m) => m.displayName).join(', '),
      child: ExcludeSemantics(
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: MitlistSpacing.sm,
          runSpacing: MitlistSpacing.sm,
          children: [
            for (final m in shown) circle(avatarInitials(m.displayName)),
            if (extra > 0) circle('+$extra', more: true),
          ],
        ),
      ),
    );
  }
}

/// The raw code, quietly, so it can still be read out or cross-checked.
class _CodeLine extends StatelessWidget {
  const _CodeLine({required this.code});

  final String code;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;

    return Semantics(
      label: l10n.authJoinInviteCodeSemantic(code),
      child: Text(
        code,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
              letterSpacing: 1.2,
            ),
        textAlign: TextAlign.center,
      ),
    );
  }
}
