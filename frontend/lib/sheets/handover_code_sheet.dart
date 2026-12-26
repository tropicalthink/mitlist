import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../l10n/app_localizations.dart';
import '../theme/spacing.dart';
import '../utils/handover_code.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/app_input.dart';

/// "Code from your other device": the code typed by hand opens the page that
/// says whose it is (HandoverScreen).
Future<void> showHandoverCodeSheet(BuildContext context) =>
    showAppBottomSheet<void>(
      context: context,
      title: AppLocalizations.of(context)!.handoverUseCode,
      body: const _HandoverCodeBody(),
    );

class _HandoverCodeBody extends StatefulWidget {
  const _HandoverCodeBody();

  @override
  State<_HandoverCodeBody> createState() => _HandoverCodeBodyState();
}

class _HandoverCodeBodyState extends State<_HandoverCodeBody> {
  final _typed = TextEditingController();
  final _focus = FocusNode();

  String? get _code => handoverCodeOf(_typed.text);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _typed.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _goOn() {
    final code = _code;
    if (code == null) return;
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.push('/join/$code');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppInput(
          hint: 'K7PM-3XQD',
          semanticLabel: l10n.handoverUseCode,
          controller: _typed,
          focusNode: _focus,
          autocorrect: false,
          textInputAction: TextInputAction.done,
          maxLength: 9,
          onChanged: (typed) {
            final upper = typed.toUpperCase();
            if (upper != typed) {
              _typed.value = _typed.value.copyWith(text: upper);
            }
            setState(() {});
          },
          onSubmitted: (_) => _goOn(),
        ),
        const SizedBox(height: MitlistSpacing.xs),
        Text(
          l10n.handoverUseCodeHint(l10n.handoverTitle),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: MitlistSpacing.md),
        AppButton(
          text: l10n.haveInviteContinue,
          size: AppButtonSize.lg,
          onPressed: _code == null ? null : _goOn,
        ),
      ],
    );
  }
}
