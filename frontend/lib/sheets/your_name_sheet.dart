import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../models/auth_models.dart';
import '../providers/auth_provider.dart';
import '../theme/spacing.dart';
import '../utils/friendly_error.dart';
import '../widgets/alert.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/app_input.dart';

/// "What should they call you?": the one time a guest made at the first
/// launch is asked for a name, right before it is shown to others (D-79).
/// True once saved.
Future<bool?> showYourNameSheet(BuildContext context) {
  final l10n = AppLocalizations.of(context)!;
  return showAppBottomSheet<bool>(
    context: context,
    title: l10n.yourNameTitle,
    body: const _YourNameBody(),
  );
}

class _YourNameBody extends ConsumerStatefulWidget {
  const _YourNameBody();

  @override
  ConsumerState<_YourNameBody> createState() => _YourNameBodyState();
}

class _YourNameBodyState extends ConsumerState<_YourNameBody> {
  final _name = TextEditingController();
  final _focus = FocusNode();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
    // The one thing to fill in, so it is ready to type in.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final text = _name.text.trim();
    if (text.isEmpty || _saving) return;
    final parts = text.split(RegExp(r'\s+'));
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final auth = await ref.read(authServiceProviderAsync.future);
      await auth.updateMe(UpdateUserRequest(
        firstName: parts.first,
        lastName: parts.length > 1 ? parts.skip(1).join(' ') : '',
      ));
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = friendlyErrorMessage(e, AppLocalizations.of(context)!);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.yourNameBody,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: MitlistSpacing.md),
        AppInput(
          label: l10n.inviteJoinNameLabel,
          hint: l10n.inviteJoinNameHint,
          controller: _name,
          focusNode: _focus,
          enabled: !_saving,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.name],
          maxLength: 80,
          onSubmitted: (_) => _save(),
        ),
        if (_error != null) ...[
          const SizedBox(height: MitlistSpacing.sm),
          AppAlert(type: AppAlertType.error, message: _error!),
        ],
        const SizedBox(height: MitlistSpacing.md),
        AppButton(
          text: l10n.yourNameSave,
          size: AppButtonSize.lg,
          isLoading: _saving,
          onPressed: _name.text.trim().isEmpty ? null : _save,
        ),
      ],
    );
  }
}
