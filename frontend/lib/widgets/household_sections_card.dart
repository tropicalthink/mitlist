import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../models/section_models.dart';
import '../providers/section_provider.dart';
import '../services/section_service.dart';
import '../theme/spacing.dart';
import 'app_button.dart';
import 'app_card.dart';
import 'app_dialog.dart';
import 'app_divider.dart';
import 'app_icon.dart';
import 'app_input.dart';
import 'app_toast.dart';
import 'member_search.dart';

/// Household settings' sections (plans/064): floors or kitchens of a big
/// household. Shown only for a big household, on a server that has them. Anyone may join
/// or leave one; [isAdmin] adds, renames and deletes them: anyone on a server
/// without an admin (D-82), else the household's admin.
class HouseholdSectionsCard extends ConsumerWidget {
  const HouseholdSectionsCard({
    super.key,
    required this.groupId,
    required this.activeMembers,
    required this.meId,
    required this.isAdmin,
    required this.serverHasSections,
    this.framed = true,
  });

  /// False inside household settings' Sections sheet: no card and no title
  /// of its own, the sheet has both.
  final bool framed;

  final String groupId;
  final int activeMembers;
  final String? meId;
  final bool isAdmin;

  /// Whether the server has sections at all: a big household on an older
  /// server sees no card.
  final bool serverHasSections;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!serverHasSections) return const SizedBox.shrink();
    final sections = ref.watch(householdSectionsProvider(groupId)).valueOrNull;
    if (sections == null || !isBigHousehold(activeMembers)) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: framed
                  ? Semantics(
                      header: true,
                      child: Text(l10n.sectionsTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleSmall),
                    )
                  : Text(l10n.sectionsHint, style: textTheme.bodySmall),
            ),
            if (isAdmin)
              AppButton(
                size: AppButtonSize.sm,
                variant: AppButtonVariant.ghost,
                text: l10n.sectionsAdd,
                icon: const AppIcon(name: 'plus'),
                onPressed: () => _edit(context, ref, null),
              ),
          ],
        ),
        if (framed) ...[
          const SizedBox(height: MitlistSpacing.xs),
          Text(l10n.sectionsHint, style: textTheme.bodySmall),
        ],
        if (sections.isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.sm),
          const AppDivider(),
          for (final section in sections) _row(context, ref, section),
        ],
      ],
    );
    if (!framed) return content;
    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.lg),
      child: AppCard(variant: AppCardVariant.outlined, child: content),
    );
  }

  Widget _row(BuildContext context, WidgetRef ref, HouseholdSection section) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final mine = meId != null && section.memberIds.contains(meId);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(section.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium),
                Text(l10n.sectionsPeople(section.memberIds.length),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall),
              ],
            ),
          ),
          AppButton(
            size: AppButtonSize.sm,
            variant: AppButtonVariant.ghost,
            text: mine ? l10n.sectionsLeave : l10n.sectionsJoin,
            onPressed: () => _run(
                context,
                ref,
                (service) => mine
                    ? service.leave(groupId, section.id)
                    : service.join(groupId, section.id)),
          ),
          if (isAdmin)
            IconButton(
              tooltip: l10n.sectionsChange,
              icon: const AppIcon(name: 'pencil', size: 18),
              onPressed: () => _edit(context, ref, section),
            ),
        ],
      ),
    );
  }

  /// Adds a section (null) or renames or deletes one.
  Future<void> _edit(
      BuildContext context, WidgetRef ref, HouseholdSection? section) async {
    final l10n = AppLocalizations.of(context)!;
    var typed = section?.name ?? '';
    final result = await showAppDialog<({bool delete, String name})>(
      context: context,
      title: section == null ? l10n.sectionsAdd : section.name,
      body: _SectionNameField(
        initial: typed,
        onChanged: (value) => typed = value,
      ),
      actions: [
        if (section != null)
          AppButton(
            text: l10n.sectionsDelete,
            variant: AppButtonVariant.outline,
            color: AppButtonColor.error,
            onPressed: () =>
                Navigator.of(context).pop((delete: true, name: '')),
          ),
        AppButton(
          text: section == null ? l10n.commonAdd : l10n.commonSave,
          onPressed: () =>
              Navigator.of(context).pop((delete: false, name: typed.trim())),
        ),
      ],
    );
    if (result == null || !context.mounted) return;
    if (result.delete) {
      await _run(context, ref, (s) => s.delete(groupId, section!.id));
    } else if (result.name.isNotEmpty) {
      await _run(
          context,
          ref,
          (s) => section == null
              ? s.create(groupId, result.name)
              : s.rename(groupId, section.id, result.name));
    }
  }

  Future<void> _run(BuildContext context, WidgetRef ref,
      Future<void> Function(SectionService service) action) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      await action(await ref.read(sectionServiceProvider.future));
    } catch (_) {
      if (context.mounted) {
        AppToast.error(context, l10n.commonSomethingWentWrong);
      }
    }
    ref.invalidate(householdSectionsProvider(groupId));
  }
}

/// The dialog's name field; it owns its controller, which lives as long as
/// the dialog does (also through its closing animation).
class _SectionNameField extends StatefulWidget {
  const _SectionNameField({required this.initial, required this.onChanged});

  final String initial;
  final ValueChanged<String> onChanged;

  @override
  State<_SectionNameField> createState() => _SectionNameFieldState();
}

class _SectionNameFieldState extends State<_SectionNameField> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AppInput(
      controller: _controller,
      label: l10n.commonName,
      hint: l10n.sectionsNameHint,
      maxLength: 60,
      onChanged: widget.onChanged,
    );
  }
}
