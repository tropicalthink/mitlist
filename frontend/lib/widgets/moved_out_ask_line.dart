import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/group_models.dart';
import '../providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import '../providers/group_provider.dart';
import '../providers/list_provider.dart' show sseServiceProvider;
import '../providers/oauth_provider.dart' show serverFeaturesProvider;
import '../providers/presence_provider.dart';
import '../services/sse_service.dart';
import '../theme/spacing.dart';
import '../utils/friendly_error.dart';
import '../utils/household_seniority.dart';
import '../utils/meal_home_line.dart' show memberFirstName;
import 'app_button.dart';
import 'app_icon.dart';
import 'app_toast.dart';

/// Live events after which the roster may say something new about a
/// "Moved out": asked, answered, withdrawn.
const _rosterEvents = {
  'member:joined',
  'member:left',
  'member:removed',
  'member:updated',
  'group:updated',
};

/// The person someone said moved out (D-82): "Alex says you moved out. You
/// leave on 25 Dec.", with "I still live here" and "That's right". On Home
/// and in household settings, part of the screen: it takes no slot of the
/// prompt budget and cannot be put away, as the day is real. Nothing on a
/// server without `household_seniority`, or when nobody asked.
class MovedOutAskLine extends ConsumerStatefulWidget {
  const MovedOutAskLine({
    super.key,
    required this.groupId,
    this.padding = const EdgeInsets.only(bottom: MitlistSpacing.md),
    this.onAnswered,
  });

  final String groupId;
  final EdgeInsetsGeometry padding;

  /// Called after either answer has been saved (household settings reloads
  /// its own roster).
  final VoidCallback? onAnswered;

  @override
  ConsumerState<MovedOutAskLine> createState() => _MovedOutAskLineState();
}

class _MovedOutAskLineState extends ConsumerState<MovedOutAskLine> {
  StreamSubscription<SseEvent>? _live;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _live = ref.read(sseServiceProvider).events.listen((event) {
      if (!mounted || event.groupId != widget.groupId) return;
      if (!_rosterEvents.contains(event.type) && !event.isResync) return;
      ref.invalidate(boardMembersProvider(widget.groupId));
    });
  }

  @override
  void dispose() {
    _live?.cancel();
    super.dispose();
  }

  Future<void> _answer(GroupMemberProfile me, {required bool stay}) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() => _busy = true);
    try {
      final svc = await ref.read(groupServiceProviderAsync.future);
      if (stay) {
        await svc.cancelMovedOut(widget.groupId, me.userId);
      } else {
        // Their own word now: the day stays, the ask is answered.
        await svc.setMemberStay(widget.groupId, me.userId, me.leavesOn);
      }
      ref.invalidate(boardMembersProvider(widget.groupId));
      widget.onAnswered?.call();
      if (!mounted) return;
      AppToast.success(
        context,
        stay
            ? l10n.movedOutStillHereDone
            : l10n.memberStaySetYou(_day(context, me.leavesOn!)),
      );
    } catch (e) {
      if (!mounted) return;
      AppToast.error(context, friendlyErrorMessage(e, l10n));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _day(BuildContext context, DateTime day) =>
      DateFormat.MMMd(Localizations.localeOf(context).toLanguageTag())
          .format(day);

  @override
  Widget build(BuildContext context) {
    final seniority = ref.watch(serverFeaturesProvider
            .select((f) => f.valueOrNull?.householdSeniority)) ??
        false;
    if (!seniority) return const SizedBox.shrink();
    final roster = ref.watch(boardMembersProvider(widget.groupId)).valueOrNull;
    final meId = ref.watch(currentUserIdProvider).valueOrNull;
    if (roster == null) return const SizedBox.shrink();
    final me = movedOutAskOn(roster, meId);
    if (me == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final askerName = roster
            .where((m) => m.userId == me.leaveRequestedBy)
            .map((m) => m.displayName)
            .firstOrNull ??
        '';
    final text = l10n.movedOutAskLine(
      memberFirstName(askerName, l10n),
      _day(context, me.leavesOn!),
    );
    return Padding(
      padding: widget.padding,
      child: Semantics(
        container: true,
        liveRegion: true,
        child: DecoratedBox(
          key: const ValueKey('moved-out-ask-line'),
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
                        name: 'home',
                        size: 20,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: MitlistSpacing.sm),
                    Expanded(
                      child: Text(
                        text,
                        style: theme.textTheme.bodyLarge,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: MitlistSpacing.md),
                Wrap(
                  spacing: MitlistSpacing.sm,
                  runSpacing: MitlistSpacing.sm,
                  children: [
                    AppButton(
                      key: const ValueKey('moved-out-still-here'),
                      text: l10n.movedOutAskStillHere,
                      variant: AppButtonVariant.outline,
                      size: AppButtonSize.sm,
                      onPressed: _busy ? null : () => _answer(me, stay: true),
                    ),
                    AppButton(
                      key: const ValueKey('moved-out-thats-right'),
                      text: l10n.movedOutAskConfirm,
                      variant: AppButtonVariant.ghost,
                      size: AppButtonSize.sm,
                      onPressed: _busy ? null : () => _answer(me, stay: false),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
