import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/group_models.dart';
import '../models/member_claim_models.dart';
import '../providers/group_provider.dart';
import '../services/api_error_mapper.dart' show ApiException;
import '../theme/animations.dart';
import '../theme/spacing.dart';
import '../utils/format_currency.dart';
import '../utils/friendly_error.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/app_toast.dart';
import '../widgets/spinner.dart';

/// What the review sheet ended with.
enum ThatWasMeOutcome { none, claimed, merged, refused }

/// "That was me" (D-83): the review before anything happens, for the person
/// saying a guest was them ([claimerName] null) and for a housemate asked to
/// confirm someone's word. It shows what moves, the guest's balance and the
/// move-in day kept, then does what the reader says: this is the safety, as
/// a merge has no undo.
class ThatWasMeSheet extends ConsumerStatefulWidget {
  const ThatWasMeSheet({
    super.key,
    required this.groupId,
    required this.guestId,
    required this.guestName,
    this.claimerName,
  });

  final String groupId;
  final String guestId;
  final String guestName;

  /// Who said it, for a housemate confirming; null when the reader is the
  /// one saying it.
  final String? claimerName;

  bool get confirming => claimerName != null;

  static Future<ThatWasMeOutcome> show(
    BuildContext context, {
    required String groupId,
    required String guestId,
    required String guestName,
    String? claimerName,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    final answer = await showAppBottomSheet<ThatWasMeOutcome>(
      context: context,
      title: claimerName == null
          ? l10n.thatWasMeTitle(guestName)
          : l10n.thatWasMeConfirmTitle(claimerName),
      body: ThatWasMeSheet(
        groupId: groupId,
        guestId: guestId,
        guestName: guestName,
        claimerName: claimerName,
      ),
    );
    return answer ?? ThatWasMeOutcome.none;
  }

  /// "That was me" about [guest], and what happens next in a toast. True when
  /// it was said. [pair]: only the two of them live there, so it completes by
  /// itself after a day.
  static Future<bool> claim(
    BuildContext context, {
    required String groupId,
    required GroupMemberProfile guest,
    required bool pair,
  }) async {
    final outcome = await show(
      context,
      groupId: groupId,
      guestId: guest.userId,
      guestName: guest.displayName,
    );
    if (!context.mounted || outcome != ThatWasMeOutcome.claimed) return false;
    final l10n = AppLocalizations.of(context)!;
    AppToast.success(
      context,
      pair
          ? l10n.thatWasMePairToast(
              DateFormat.MMMEd(Localizations.localeOf(context).toLanguageTag())
                  .add_jm()
                  .format(DateTime.now().add(const Duration(days: 1))))
          : l10n.thatWasMeAskedToast,
    );
    return true;
  }

  @override
  ConsumerState<ThatWasMeSheet> createState() => _ThatWasMeSheetState();
}

/// The server's reason for a refusal (`seen_recently`, ...), if any.
String? claimRefusalReason(Object error) {
  if (error is! ApiException) return null;
  final data = error.cause?.response?.data;
  return data is Map ? data['reason'] as String? : null;
}

class _ThatWasMeSheetState extends ConsumerState<ThatWasMeSheet> {
  MemberClaimPreview? _preview;
  Object? _loadError;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final svc = await ref.read(groupServiceProviderAsync.future);
      final preview =
          await svc.memberClaimPreview(widget.groupId, widget.guestId);
      if (mounted) setState(() => _preview = preview);
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  String _refusal(Object e, AppLocalizations l10n) =>
      switch (claimRefusalReason(e)) {
        'seen_recently' => l10n.thatWasMeSeenRecently(widget.guestName),
        'guest_returned' => l10n.thatWasMeReturned(widget.guestName),
        'claimed_recently' => l10n.thatWasMeRefusedRecently(widget.guestName),
        _ => friendlyErrorMessage(e, l10n),
      };

  Future<void> _act(
      Future<void> Function() call, ThatWasMeOutcome outcome) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() => _busy = true);
    try {
      await call();
      if (mounted) Navigator.of(context).pop(outcome);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppToast.error(context, _refusal(e, l10n));
    }
  }

  Future<void> _yes() async {
    final svc = await ref.read(groupServiceProviderAsync.future);
    if (widget.confirming) {
      await _act(() => svc.confirmMemberClaim(widget.groupId, widget.guestId),
          ThatWasMeOutcome.merged);
    } else {
      await _act(() async {
        await svc.claimMember(widget.groupId, widget.guestId);
      }, ThatWasMeOutcome.claimed);
    }
  }

  Future<void> _no() async {
    final svc = await ref.read(groupServiceProviderAsync.future);
    await _act(() => svc.refuseMemberClaim(widget.groupId, widget.guestId),
        ThatWasMeOutcome.refused);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final guest = widget.guestName;
    final person = widget.claimerName;
    final p = _preview;

    final children = <Widget>[
      Text(
        person == null
            ? l10n.thatWasMeIntro(guest)
            : l10n.thatWasMeConfirmIntro(person, guest),
        style: theme.textTheme.bodyLarge,
      ),
      const SizedBox(height: MitlistSpacing.md),
    ];
    if (p == null) {
      children.add(_loadError == null
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: MitlistSpacing.md),
              child: Center(child: AppSpinner.page()),
            )
          : Text(friendlyErrorMessage(_loadError!, l10n), style: muted));
    } else {
      final counts = [
        if (p.items > 0) l10n.thatWasMeItems(p.items),
        if (p.expenses > 0) l10n.thatWasMeExpenses(p.expenses),
        if (p.choreTurns > 0) l10n.thatWasMeChores(p.choreTurns),
        if (p.recipes > 0) l10n.thatWasMeRecipes(p.recipes),
        if (p.notes > 0) l10n.thatWasMeNotes(p.notes),
      ];
      final amount = p.currency.isEmpty
          ? ''
          : formatCurrency(p.balance.abs(), p.currency,
              locale: l10n.localeName);
      // Someone who came back mostly goes by the same name again.
      final before = guest == person ? l10n.thatWasMeEarlier(guest) : guest;
      final balance = p.balance == 0 || amount.isEmpty
          ? l10n.thatWasMeBalanceEven(before)
          : p.balance > 0
              ? l10n.thatWasMeBalanceOwed(before, amount)
              : l10n.thatWasMeBalanceOwes(before, amount);
      final completes = p.completesAt;
      children.addAll([
        Semantics(
          header: true,
          child:
              Text(l10n.thatWasMeMovesLabel, style: theme.textTheme.titleSmall),
        ),
        const SizedBox(height: MitlistSpacing.xs),
        Text(
          counts.isEmpty ? l10n.thatWasMeNothing : counts.join(' · '),
          key: const ValueKey('that-was-me-counts'),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: MitlistSpacing.md),
        Text(balance,
            key: const ValueKey('that-was-me-balance'),
            style: theme.textTheme.bodyMedium),
        if (p.balance != 0)
          Text(
            person == null
                ? l10n.thatWasMeBalanceNoteYou
                : l10n.thatWasMeBalanceNoteThem(person),
            style: muted,
          ),
        if (p.movedInAt case final movedIn?) ...[
          const SizedBox(height: MitlistSpacing.md),
          Text(
            person == null
                ? l10n.thatWasMeMovedInYou(
                    DateFormat.yMMMM(locale).format(movedIn.toLocal()))
                : l10n.thatWasMeMovedInThem(
                    person, DateFormat.yMMMM(locale).format(movedIn.toLocal())),
            style: theme.textTheme.bodyMedium,
          ),
        ],
        const SizedBox(height: MitlistSpacing.md),
        if (!widget.confirming)
          Text(
            completes != null
                ? l10n.thatWasMeCompletesOn(
                    guest,
                    DateFormat.MMMEd(locale)
                        .add_jm()
                        .format(completes.toLocal()))
                : l10n.thatWasMeWaits(guest),
            style: muted,
          ),
        Text(l10n.thatWasMeNoUndo, style: muted),
      ]);
    }
    children.addAll([
      const SizedBox(height: MitlistSpacing.lg),
      AppButton(
        key: const ValueKey('that-was-me-yes'),
        text: person == null
            ? l10n.thatWasMeYes
            : l10n.thatWasMeConfirmYes(person),
        onPressed: p == null || _busy ? null : _yes,
      ),
      const SizedBox(height: MitlistSpacing.sm),
      if (widget.confirming)
        AppButton(
          key: const ValueKey('that-was-me-no'),
          text: l10n.thatWasMeConfirmNo,
          variant: AppButtonVariant.outline,
          onPressed: _busy ? null : _no,
        )
      else
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.ghost,
          onPressed: _busy
              ? null
              : () => Navigator.of(context).pop(ThatWasMeOutcome.none),
        ),
    ]);
    // What moves is read as the sheet opens: it grows to it, not jumps.
    return AnimatedSize(
      duration: MitlistAnimations.resolve(
          context, SpringCurve.settleTime(MitlistSprings.snap)),
      curve: const SpringCurve(MitlistSprings.snap),
      alignment: Alignment.topCenter,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}
