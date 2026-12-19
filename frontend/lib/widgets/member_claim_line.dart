import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../models/group_models.dart';
import '../models/member_claim_models.dart';
import '../providers/list_provider.dart' show sseServiceProvider;
import '../providers/member_claims_provider.dart';
import '../providers/presence_provider.dart';
import '../services/sse_service.dart';
import '../sheets/that_was_me_sheet.dart';
import '../theme/spacing.dart';
import '../utils/meal_home_line.dart' show memberFirstName;
import 'app_button.dart';
import 'app_icon.dart';
import 'app_toast.dart';

/// Live events after which a claim may have been made, answered or ended.
const _claimEvents = {
  'member:joined',
  'member:left',
  'member:removed',
  'member:updated',
  'group:updated',
};

/// A housemate's "That was me" the reader is asked to confirm (D-83): "Sam
/// says Happy Otter was them, on another phone." with Review, which opens the
/// review sheet (yes or no). On Home and in household settings, part of the
/// screen like the "Moved out" line: no prompt budget, and it stays until
/// someone answers. Nothing on a server without `member_merge`.
class MemberClaimLine extends ConsumerStatefulWidget {
  const MemberClaimLine({
    super.key,
    required this.groupId,
    this.padding = const EdgeInsets.only(bottom: MitlistSpacing.md),
    this.onAnswered,
  });

  final String groupId;
  final EdgeInsetsGeometry padding;

  /// Called after an answer was saved (household settings reloads its
  /// roster).
  final VoidCallback? onAnswered;

  @override
  ConsumerState<MemberClaimLine> createState() => _MemberClaimLineState();
}

class _MemberClaimLineState extends ConsumerState<MemberClaimLine> {
  StreamSubscription<SseEvent>? _live;

  @override
  void initState() {
    super.initState();
    _live = ref.read(sseServiceProvider).events.listen((event) {
      if (!mounted || event.groupId != widget.groupId) return;
      if (!_claimEvents.contains(event.type) && !event.isResync) return;
      ref.invalidate(memberClaimsProvider(widget.groupId));
    });
  }

  @override
  void dispose() {
    _live?.cancel();
    super.dispose();
  }

  Future<void> _review(MemberClaim claim, String guest, String person) async {
    final l10n = AppLocalizations.of(context)!;
    final outcome = await ThatWasMeSheet.show(
      context,
      groupId: widget.groupId,
      guestId: claim.guestId,
      guestName: guest,
      claimerName: person,
    );
    if (!mounted || outcome == ThatWasMeOutcome.none) return;
    ref.invalidate(memberClaimsProvider(widget.groupId));
    ref.invalidate(boardMembersProvider(widget.groupId));
    widget.onAnswered?.call();
    AppToast.success(
      context,
      outcome == ThatWasMeOutcome.merged
          ? l10n.thatWasMeMergedToast(guest, person)
          : l10n.thatWasMeRefusedToast,
    );
  }

  @override
  Widget build(BuildContext context) {
    final claims = ref.watch(memberClaimsProvider(widget.groupId)).valueOrNull;
    final claim = claims?.claims.where((c) => c.canConfirm).firstOrNull;
    if (claim == null) return const SizedBox.shrink();
    final roster =
        ref.watch(boardMembersProvider(widget.groupId)).valueOrNull ??
            const <GroupMemberProfile>[];
    final l10n = AppLocalizations.of(context)!;
    String shown(String id) =>
        roster
            .where((m) => m.userId == id)
            .map((m) => m.displayName.trim())
            .firstOrNull ??
        '';
    final person = memberFirstName(shown(claim.claimerId), l10n);
    // A guest's name is the placeholder as a whole ("Happy Otter").
    final guestName = shown(claim.guestId);
    final guest = guestName.isEmpty ? l10n.activityMember : guestName;
    final theme = Theme.of(context);
    return Padding(
      padding: widget.padding,
      child: Semantics(
        container: true,
        liveRegion: true,
        child: DecoratedBox(
          key: const ValueKey('member-claim-line'),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(MitlistSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: AppIcon(
                        name: 'userGroup',
                        size: 20,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: MitlistSpacing.sm),
                    Expanded(
                      child: Text(
                        l10n.memberClaimLine(person, guest),
                        style: theme.textTheme.bodyLarge,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: MitlistSpacing.md),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: AppButton(
                    key: const ValueKey('member-claim-review'),
                    text: l10n.memberClaimReview,
                    variant: AppButtonVariant.outline,
                    size: AppButtonSize.sm,
                    onPressed: () => _review(claim, guest, person),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
