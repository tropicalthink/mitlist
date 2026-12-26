import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../l10n/app_localizations.dart';
import '../models/group_models.dart';
import '../providers/group_provider.dart';
import '../providers/oauth_provider.dart' show serverFeaturesProvider;
import '../screens/auth/link_scan_screen.dart';
import '../services/product_events.dart';
import '../theme/spacing.dart';
import '../utils/friendly_error.dart';
import '../utils/handover_code.dart';
import '../utils/haptics.dart';
import '../utils/invite_link.dart';
import '../utils/open_joined_household.dart';
import '../utils/server_link.dart';
import '../widgets/alert.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/app_input.dart';
import '../widgets/app_toast.dart';

/// "I have an invite": a typed, pasted or scanned code. Once the code looks
/// whole, the line above the button says where it leads ("You're about to
/// join Sam's household · 3 people"). Signed in, Join joins and opens the
/// household's newest list (D-79), as an invite link does. Signed out (the
/// first screen's corner), Continue opens the invite's page, where the person
/// gives a name.
class JoinHouseholdSheet extends ConsumerStatefulWidget {
  const JoinHouseholdSheet({super.key, this.signedIn = true});

  final bool signedIn;

  static Future<Group?> show(BuildContext context, {bool signedIn = true}) {
    final l10n = AppLocalizations.of(context)!;
    return showAppBottomSheet<Group>(
      context: context,
      title: signedIn ? l10n.sheetJoinTitle : l10n.haveInviteTitle,
      body: JoinHouseholdSheet(signedIn: signedIn),
    );
  }

  @override
  ConsumerState<JoinHouseholdSheet> createState() => _JoinHouseholdSheetState();
}

class _JoinHouseholdSheetState extends ConsumerState<JoinHouseholdSheet> {
  /// What a code read out loud looks like.
  static const _spokenExample = 'KRMP';

  final _codeController = TextEditingController();
  final _codeFocus = FocusNode();
  bool _joining = false;
  String? _error;
  Timer? _previewTimer;
  String? _previewFor;
  PublicInvitePreview? _preview;

  String get _code => _codeController.text.trim().toUpperCase();

  bool get _canJoin => _code.length >= 4 && !_joining;

  @override
  void initState() {
    super.initState();
    // The one thing to fill in, so it is ready to type in.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _codeFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    _codeFocus.dispose();
    _codeController.dispose();
    super.dispose();
  }

  /// Looks the code up a moment after typing stops, so the line under the
  /// field can say whose household it is before anyone commits.
  void _schedulePreview() {
    _previewTimer?.cancel();
    final code = _code;
    if (code.length < 4 || handoverCodeOf(code) != null) {
      if (_preview != null) setState(() => _preview = null);
      return;
    }
    _previewTimer = Timer(const Duration(milliseconds: 350), () async {
      try {
        final svc = await ref.read(groupServiceProviderAsync.future);
        final preview = await svc.previewInvitePublic(code);
        if (!mounted || _code != code) return;
        setState(() {
          _preview = preview;
          _previewFor = code;
        });
      } catch (_) {
        // The lookup is a courtesy; joining is the real check.
        if (mounted && _code == code) setState(() => _preview = null);
      }
    });
  }

  Future<void> _onJoin() async {
    if (!_canJoin) return;
    final code = _code;
    final router = GoRouter.of(context);
    // Held before the join: a sheet swiped away mid-join has still joined,
    // and the household must become the active one all the same.
    final container = ProviderScope.containerOf(context, listen: false);
    // Their own code from another device, not an invite: its page takes over.
    final handover = handoverCodeOf(code);
    if (handover != null) {
      Navigator.of(context).pop();
      unawaited(router.push('/join/$handover'));
      return;
    }
    if (!widget.signedIn) {
      // Closed first: signed out, the invite's page is the welcome page with
      // the code, the same page this sheet lies on, so the navigator keeps
      // it and would keep the sheet over it.
      Navigator.of(context).pop();
      router.go('/join/${Uri.encodeComponent(code)}');
      return;
    }
    setState(() {
      _joining = true;
      _error = null;
    });
    try {
      final svc = await ref.read(groupServiceProviderAsync.future);
      final group = await svc.joinGroup(JoinGroupRequest(code: code));
      ProductEvents.instance.householdStarted(
        ProductEventName.householdJoined,
        group.id,
        source: 'code',
      );
      final landing = await landingAfterJoinIn(container, group);
      if (!mounted) return;
      unawaited(Haptics.success());
      // Swiped away while the join was on its way: joined all the same (the
      // household is the active one), but no second pop, which would take
      // the page under the sheet, and no jump they did not wait for.
      if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
      Navigator.of(context).pop(group);
      router.go(landing ?? '/home');
    } catch (e) {
      if (!mounted) return;
      unawaited(Haptics.failure());
      setState(() {
        _joining = false;
        _error = friendlyErrorMessage(e, AppLocalizations.of(context)!);
      });
    }
  }

  /// A link of another mitlist server: its household is not on this one, so
  /// the page that asks about that server takes over.
  bool _openElsewhere(String text) {
    final link = linkToAnotherServer(
        ProviderScope.containerOf(context, listen: false), text);
    if (link == null) return false;
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    unawaited(router.push(link.path));
    return true;
  }

  /// Fills the code field from the clipboard: a bare code, a link, or the
  /// message the app shares.
  Future<void> _pasteCode() async {
    final l10n = AppLocalizations.of(context)!;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text;
    if (text != null && _openElsewhere(text)) return;
    final code = text == null ? null : extractInviteCode(text);
    if (code == null) {
      unawaited(Haptics.failure());
      AppToast.info(context, l10n.joinPasteNoCode);
      return;
    }
    _setCode(code);
    AppToast.success(context, l10n.joinPasteFilled);
  }

  void _setCode(String code) {
    _codeController.value = TextEditingValue(
      text: code,
      selection: TextSelection.collapsed(offset: code.length),
    );
    setState(() => _error = null);
    _schedulePreview();
  }

  Future<void> _scanCode() async {
    final text = await LinkScanScreen.show(context);
    if (!mounted || text == null || _openElsewhere(text)) return;
    final code = extractInviteCode(text);
    if (code == null) return;
    _setCode(code);
    await _onJoin();
  }

  String? _previewLine(AppLocalizations l10n) {
    final preview = _preview;
    if (preview == null || _previewFor != _code) return null;
    if (preview.status == InviteStatus.expired) {
      return l10n.welcomeInviteExpiredTitle;
    }
    final inviter = preview.inviterName;
    return inviter == null
        ? l10n.joinPreviewHousehold(preview.householdName, preview.memberCount)
        : l10n.joinPreviewInviter(inviter, preview.memberCount);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final previewLine = _previewLine(l10n);
    final spoken =
        ref.watch(serverFeaturesProvider).valueOrNull?.spokenInvites ?? false;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_error != null) ...[
          AppAlert(type: AppAlertType.error, message: _error!),
          const SizedBox(height: MitlistSpacing.md),
        ],
        // One line where it fits; with large text the buttons go under.
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ExcludeSemantics(
                child: Text(
                  l10n.sheetJoinCodeLabel,
                  style: textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Wrap(
                children: [
                  if (canScanLinks)
                    AppButton(
                      variant: AppButtonVariant.ghost,
                      color: AppButtonColor.primary,
                      size: AppButtonSize.sm,
                      text: l10n.joinScanButton,
                      icon: const Icon(Icons.qr_code_scanner_rounded, size: 16),
                      onPressed: _joining ? null : _scanCode,
                    ),
                  AppButton(
                    variant: AppButtonVariant.ghost,
                    color: AppButtonColor.primary,
                    size: AppButtonSize.sm,
                    text: l10n.joinPasteButton,
                    icon: const Icon(Icons.content_paste_rounded, size: 16),
                    onPressed: _joining ? null : _pasteCode,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: MitlistSpacing.xs),
        AppInput(
          hint: spoken ? _spokenExample : l10n.sheetJoinCodeExample,
          semanticLabel: l10n.sheetJoinCodeLabel,
          controller: _codeController,
          focusNode: _codeFocus,
          // A code is no word: a keyboard that "corrects" it breaks it.
          autocorrect: false,
          enabled: !_joining,
          textInputAction: TextInputAction.done,
          // Codes are ADJ-NOUN-<13 chars> (up to 29 chars today), or the four
          // spoken letters; headroom so a longer wordlist never truncates.
          maxLength: 40,
          prefixIcon: const Icon(Icons.confirmation_number_outlined),
          onChanged: (val) {
            final upper = val.toUpperCase();
            if (upper != val) {
              _codeController.value = _codeController.value.copyWith(
                text: upper,
                selection: TextSelection.collapsed(offset: upper.length),
              );
            }
            setState(() => _error = null);
            _schedulePreview();
          },
          onSubmitted: (_) => _onJoin(),
          keyboardType: TextInputType.text,
        ),
        const SizedBox(height: MitlistSpacing.xs),
        Text(
          spoken ? l10n.joinCodeFormatHintSpoken : l10n.joinCodeFormatHint,
          style: textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: MitlistSpacing.md),
        if (previewLine != null) ...[
          Text(
            previewLine,
            key: const ValueKey('join-preview-line'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurface),
          ),
          const SizedBox(height: MitlistSpacing.sm),
        ],
        SizedBox(
          width: double.infinity,
          child: AppButton(
            variant: AppButtonVariant.solid,
            color: AppButtonColor.primary,
            size: AppButtonSize.lg,
            text: !widget.signedIn
                ? l10n.haveInviteContinue
                : _joining
                    ? l10n.authJoinJoining
                    : l10n.sheetJoinJoin,
            isLoading: _joining,
            onPressed: _canJoin ? _onJoin : null,
          ),
        ),
      ],
    );
  }
}
