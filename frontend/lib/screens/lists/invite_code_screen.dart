import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../l10n/app_localizations.dart';
import '../../models/group_models.dart';
import '../../providers/list_provider.dart';
import '../../providers/oauth_provider.dart';
import '../../providers/presence_provider.dart';
import '../../services/sse_service.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../utils/friendly_error.dart';
import '../../utils/invite_link.dart';
import '../../utils/list_share.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/list/list_household_lines.dart' show firstNameOf;
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/spinner.dart';

/// "Show a code" (D-79): the household's invite as a big QR code and the
/// code itself in letters readable across a kitchen. From a server with
/// spoken codes it is the four letters (good for 48 hours); otherwise the
/// normal code.
class InviteCodeScreen extends ConsumerWidget {
  const InviteCodeScreen({
    super.key,
    required this.groupId,
    required this.householdName,
  });

  final String groupId;
  final String householdName;

  static Future<void> show(
    BuildContext context, {
    required String groupId,
    required String householdName,
  }) {
    // Never a code from days ago that stopped working.
    dropStaleHouseholdInvite(ProviderScope.containerOf(context), groupId);
    return Navigator.of(context, rootNavigator: true)
        .push(MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) =>
          InviteCodeScreen(groupId: groupId, householdName: householdName),
    ));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final invite = ref.watch(householdInviteProvider(groupId));
    return Scaffold(
      appBar: MitlistAppBar(
        showStandardActions: false,
        title: const SizedBox.shrink(),
        leading: IconButton(
          icon: const AppIcon(name: 'xMark'),
          tooltip: l10n.commonClose,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: invite.when(
          loading: () => const Center(child: AppSpinner()),
          error: (e, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(MitlistSpacing.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(friendlyErrorMessage(e, l10n),
                      textAlign: TextAlign.center),
                  const SizedBox(height: MitlistSpacing.md),
                  AppButton(
                    text: l10n.commonRetry,
                    variant: AppButtonVariant.outline,
                    color: AppButtonColor.neutral,
                    onPressed: () =>
                        ref.invalidate(householdInviteProvider(groupId)),
                  ),
                ],
              ),
            ),
          ),
          data: (invite) => _CodeView(
            invite: invite,
            groupId: groupId,
            householdName: householdName,
            spoken:
                ref.watch(serverFeaturesProvider).valueOrNull?.spokenInvites ??
                    false,
          ),
        ),
      ),
    );
  }
}

class _CodeView extends ConsumerWidget {
  const _CodeView({
    required this.invite,
    required this.groupId,
    required this.householdName,
    required this.spoken,
  });

  final GroupInvite invite;
  final String groupId;
  final String householdName;
  final bool spoken;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final spokenCode = spoken ? invite.spokenCode : null;
    final code = spokenCode ?? invite.code;
    final link = buildWebInviteLink(
      invite.code,
      base: ref.watch(inviteLinkBaseProvider).valueOrNull,
    );
    return LayoutBuilder(builder: (context, constraints) {
      // The page's room at the sides and the white around the code.
      final qrSize =
          (constraints.maxWidth - MitlistSpacing.xl * 2 - MitlistSpacing.md * 2)
              .clamp(160.0, 320.0)
              .toDouble();
      return SingleChildScrollView(
        padding: const EdgeInsets.symmetric(
          horizontal: MitlistSpacing.xl,
          vertical: MitlistSpacing.md,
        ),
        child: Column(
          children: [
            Text(
              l10n.inviteCodeScreenTitle(householdName),
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall
                  ?.copyWith(color: scheme.onSurface),
            ),
            const SizedBox(height: MitlistSpacing.lg),
            // Dark on light in both themes: a phone camera reads that best.
            Container(
              color: Colors.white,
              padding: const EdgeInsets.all(MitlistSpacing.md),
              child: QrImageView(
                data: link,
                version: QrVersions.auto,
                size: qrSize,
                backgroundColor: Colors.white,
                eyeStyle: const QrEyeStyle(
                  eyeShape: QrEyeShape.square,
                  color: Colors.black,
                ),
                dataModuleStyle: const QrDataModuleStyle(
                  dataModuleShape: QrDataModuleShape.square,
                  color: Colors.black,
                ),
                errorCorrectionLevel: QrErrorCorrectLevel.M,
                semanticsLabel: l10n.inviteQrSemantic,
              ),
            ),
            const SizedBox(height: MitlistSpacing.lg),
            Text(
              spokenCode != null
                  ? l10n.inviteCodeScreenSay
                  : l10n.inviteCodeScreenType,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: MitlistSpacing.sm),
            Semantics(
              label: l10n.inviteCodeLabel(code),
              excludeSemantics: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  key: const ValueKey('invite-code-big'),
                  spokenCode != null ? spokenCode.split('').join(' ') : code,
                  maxLines: 1,
                  style: theme.textTheme.displayLarge?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w700,
                    letterSpacing: spokenCode != null ? 4 : 1,
                  ),
                ),
              ),
            ),
            const SizedBox(height: MitlistSpacing.sm),
            _JoinedLine(
              groupId: groupId,
              before: spokenCode != null ? l10n.inviteCodeScreenValid : '',
            ),
          ],
        ),
      );
    });
  }
}

/// How long the code works ([before]), until someone uses it: then who came
/// in, in the same place, so whoever holds up the code knows it worked. The
/// list under this screen gives the buzz.
class _JoinedLine extends ConsumerStatefulWidget {
  const _JoinedLine({required this.groupId, required this.before});

  final String groupId;
  final String before;

  @override
  ConsumerState<_JoinedLine> createState() => _JoinedLineState();
}

class _JoinedLineState extends ConsumerState<_JoinedLine> {
  StreamSubscription<SseEvent>? _sse;
  String? _joined;

  @override
  void initState() {
    super.initState();
    _sse = ref.read(sseServiceProvider).events.listen((e) {
      final userId = e.payload['user_id'];
      if (e.type != 'member:joined' ||
          e.groupId != widget.groupId ||
          userId is! String) {
        return;
      }
      setState(() => _joined = userId);
      ref.invalidate(boardMembersProvider(widget.groupId));
    });
  }

  @override
  void dispose() {
    _sse?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final roster = ref.watch(boardMembersProvider(widget.groupId)).valueOrNull;
    // The name is on its way with the new roster: the line waits for it.
    final name =
        firstNameOf(roster?.where((m) => m.userId == _joined).firstOrNull);
    return Semantics(
      liveRegion: true,
      child: AnimatedSwitcher(
        duration: MitlistAnimations.resolve(context, MitlistAnimations.fast),
        child: Text(
          name.isEmpty ? widget.before : l10n.listMemberJoined(name),
          key: ValueKey(name),
          textAlign: TextAlign.center,
          style: name.isEmpty
              ? theme.textTheme.bodyLarge
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)
              : theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
        ),
      ),
    );
  }
}
