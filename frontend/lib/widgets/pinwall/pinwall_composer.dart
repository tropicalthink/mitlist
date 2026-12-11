import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../l10n/app_localizations.dart';
import '../../models/auth_models.dart';
import '../../providers/attachment_provider.dart';
import '../../providers/chore_provider.dart';
import '../../providers/finance_provider.dart';
import '../../providers/list_provider.dart';
import '../../providers/pinwall_provider.dart';
import '../../services/background_uploads.dart';
import '../../theme/colors.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../utils/friendly_error.dart';
import '../../utils/haptics.dart';
import '../../utils/reminder_picker.dart';
import '../app_bottom_sheet.dart';
import '../app_button.dart';
import '../app_toast.dart';
import 'pinwall_note_card.dart' show pinwallReminderLabel;

/// The full pinwall note composer: text, reminder, linked entity
/// (chore/list/expense), and photo attachments. Shared between the hub's
/// inline pinwall section and the full-screen board's "Add a note" sheet so
/// both surfaces have the same capabilities.
class PinwallComposer extends ConsumerStatefulWidget {
  const PinwallComposer({
    super.key,
    required this.groupId,
    required this.me,
    this.autofocus = false,
    this.onPosted,
    this.pickImages,
  });

  final String groupId;
  final User? me;

  /// Focus the text field on mount — used inside the board's sheet, where
  /// composing is the only reason the sheet is open.
  final bool autofocus;

  /// Called once a post has been queued offline-first (its photos upload
  /// afterwards). The board sheet closes on it.
  final VoidCallback? onPosted;

  /// Picks photos for the note; the gallery's multi-picker by default.
  final Future<List<XFile>> Function()? pickImages;

  /// The composer in a sheet with the text field focused: the board's "Add a
  /// note" and the hub's Quick add. The sheet closes once the note is
  /// accepted. Every note takes the offline-first path and pins on via the
  /// live stream a frame or two later; its photos upload behind it.
  static Future<void> show(
    BuildContext context, {
    required String groupId,
    required User? me,
  }) {
    final l10n = AppLocalizations.of(context)!;
    return showAppBottomSheet<void>(
      context: context,
      title: l10n.pinwallAddNote,
      body: Builder(
        builder: (sheetContext) => PinwallComposer(
          groupId: groupId,
          me: me,
          autofocus: true,
          onPosted: () => Navigator.of(sheetContext).pop(),
        ),
      ),
    );
  }

  @override
  ConsumerState<PinwallComposer> createState() => _PinwallComposerState();
}

class _PinwallComposerState extends ConsumerState<PinwallComposer> {
  final TextEditingController _controller = TextEditingController();

  /// Photos picked for the note, read once so they show on it before it is
  /// pinned.
  final List<({XFile file, Uint8List bytes})> _pendingMedia = [];
  DateTime? _remindAt;
  String? _linkedEntityType;
  String? _linkedEntityId;
  String? _linkedEntityLabel;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pickReminderTime() async {
    unawaited(Haptics.light());
    final picked = await pickReminderDateTime(context, initial: _remindAt);
    if (!mounted || picked == null) return;
    setState(() => _remindAt = picked);
  }

  void _clearReminder() {
    if (_remindAt == null) return;
    setState(() => _remindAt = null);
  }

  /// What a note can be linked to: the household's lists, chores and
  /// expenses as this device has them (so linking works offline, things
  /// made offline included), each kind only when there is one.
  List<_LinkSection> _linkSections() {
    final groupId = widget.groupId;
    final lists =
        ref.watch(cachedListsByGroupProvider(groupId)).valueOrNull ?? const [];
    final chores =
        ref.watch(cachedCurrentChoresByGroupProvider(groupId)).valueOrNull ??
            const [];
    final expenses =
        ref.watch(cachedExpensesByGroupProvider(groupId)).valueOrNull ??
            const [];
    return [
      _LinkSection('list', [
        for (final l in lists.where((l) => !l.isArchived).take(20))
          _EntityOption(id: l.id, label: l.name),
      ]),
      _LinkSection('chore', [
        for (final c in chores.take(20))
          _EntityOption(id: c.chore.id, label: c.chore.name),
      ]),
      _LinkSection('expense', [
        for (final e in expenses.take(10))
          _EntityOption(id: e.id, label: e.description),
      ]),
    ].where((s) => s.options.isNotEmpty).toList();
  }

  /// One sheet with the things themselves under their kind, rather than a
  /// sheet asking for the kind first.
  Future<void> _pickLinkedEntity(List<_LinkSection> sections) async {
    final l10n = AppLocalizations.of(context)!;
    unawaited(Haptics.light());
    String heading(String type) => switch (type) {
          'list' => l10n.navLists,
          'chore' => l10n.navChores,
          _ => l10n.pinwallLinkExpenses,
        };

    final picked = await showAppBottomSheet<_LinkChoice>(
      context: context,
      title: l10n.pinwallLinkTo,
      body: Builder(builder: (ctx) {
        final textTheme = Theme.of(ctx).textTheme;
        final scheme = Theme.of(ctx).colorScheme;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final section in sections) ...[
              Padding(
                padding: const EdgeInsets.only(
                  top: MitlistSpacing.sm,
                  bottom: MitlistSpacing.xs,
                ),
                child: Text(
                  heading(section.type),
                  style: textTheme.labelMedium
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              for (final option in section.options)
                _LinkRow(
                  label: option.label,
                  selected: _linkedEntityId == option.id,
                  onTap: () => Navigator.of(ctx)
                      .pop(_LinkChoice(type: section.type, option: option)),
                ),
            ],
            if (_linkedEntityType != null) ...[
              const SizedBox(height: MitlistSpacing.md),
              AppButton(
                text: l10n.pinwallRemoveLink,
                variant: AppButtonVariant.ghost,
                color: AppButtonColor.error,
                onPressed: () =>
                    Navigator.of(ctx).pop(const _LinkChoice.remove()),
              ),
            ],
          ],
        );
      }),
    );

    if (!mounted || picked == null) return;
    setState(() {
      _linkedEntityType = picked.type;
      _linkedEntityId = picked.option?.id;
      _linkedEntityLabel = picked.option?.label;
    });
  }

  Future<void> _pickMedia() async {
    final pick = widget.pickImages ?? () => ImagePicker().pickMultiImage();
    final files = await pick();
    if (files.isEmpty) return;
    final picked = [
      for (final f in files) (file: f, bytes: await f.readAsBytes()),
    ];
    if (!mounted) return;
    setState(() => _pendingMedia.addAll(picked));
  }

  void _removeMedia(int index) {
    unawaited(Haptics.light());
    setState(() => _pendingMedia.removeAt(index));
  }

  /// The offline-first pin, done optimistically: the composer empties on the
  /// tap and the note arrives from the local DB stream a frame or two later.
  /// Text, reminder and linked entity all queue, so this works offline.
  /// Photos show on the note from this device at once and upload behind it
  /// ([BackgroundUploads]); one that fails stays on the note to retry. If the
  /// enqueue itself fails, everything comes back exactly as it was.
  Future<void> _postOptimistically(String content) async {
    final l10n = AppLocalizations.of(context)!;
    final uploads = ref.read(backgroundUploadsProvider);
    // Lazy reads for the uploads, which outlive this composer (its sheet
    // closes on [PinwallComposer.onPosted]).
    final container = ProviderScope.containerOf(context, listen: false);
    final restoreText = _controller.text;
    final restoreRemindAt = _remindAt;
    final restoreLink = (
      type: _linkedEntityType,
      id: _linkedEntityId,
      label: _linkedEntityLabel,
    );
    final restoreMedia = List.of(_pendingMedia);

    _controller.clear();
    _clearReminder();
    _clearLink();
    if (_pendingMedia.isNotEmpty) setState(_pendingMedia.clear);
    unawaited(Haptics.light());

    try {
      final photos = restoreMedia;
      final repo = await ref.read(pinwallRepositoryProvider.future);
      final hasLink = restoreLink.id?.isNotEmpty ?? false;
      final groupId = widget.groupId;
      final postId = await repo.createPostOfflineFirst(
        groupId,
        content: content.isEmpty ? ' ' : content,
        userId: widget.me?.id ?? '',
        remindAt: restoreRemindAt,
        linkedEntityType: hasLink ? restoreLink.type : null,
        linkedEntityId: hasLink ? restoreLink.id : null,
      );
      for (final photo in photos) {
        uploads.add(
          ownerId: postId,
          bytes: photo.bytes,
          resolveOwnerId: repo.resolveId,
          upload: () async {
            final attachments =
                await container.read(attachmentRepositoryProvider.future);
            final a = await attachments.uploadAttachment(
              groupId: groupId,
              purpose: 'pinwall_media',
              filename: photo.file.name,
              contentType: photo.file.mimeType ?? '',
              bytes: photo.bytes,
            );
            return a.id;
          },
          attach: (attachmentId) async {
            final serverId = await repo.syncPostNow(postId);
            if (serverId == null) throw StateError('note not synced yet');
            final svc =
                await container.read(pinwallServiceProviderAsync.future);
            await svc.attachPostAttachment(
              groupId: groupId,
              postId: serverId,
              attachmentId: attachmentId,
            );
            await repo.refreshPosts(groupId).catchError((_) {});
          },
        );
      }
      // Queued for the sync session; offline leaves the queued + synthetic
      // post in place until connectivity returns.
      repo.noteLocalWrite();
      if (mounted) widget.onPosted?.call();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _controller.text = restoreText;
        _controller.selection = TextSelection.collapsed(
          offset: restoreText.length,
        );
        _remindAt = restoreRemindAt;
        _linkedEntityType = restoreLink.type;
        _linkedEntityId = restoreLink.id;
        _linkedEntityLabel = restoreLink.label;
        _pendingMedia
          ..clear()
          ..addAll(restoreMedia);
      });
      AppToast.error(context, friendlyErrorMessage(e, l10n));
    }
  }

  Future<void> _post() async {
    final content = _controller.text.trim();
    if (content.isEmpty && _pendingMedia.isEmpty) return;
    await _postOptimistically(content);
  }

  void _clearLink() {
    if (_linkedEntityType == null && _linkedEntityId == null) return;
    setState(() {
      _linkedEntityType = null;
      _linkedEntityId = null;
      _linkedEntityLabel = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final linkSections = _linkSections();
    final canLink = linkSections.isNotEmpty || _linkedEntityType != null;
    return _PinwallComposerNote(
      controller: _controller,
      autofocus: widget.autofocus,
      pendingPhotos: [for (final m in _pendingMedia) m.bytes],
      onRemovePhoto: _removeMedia,
      remindAt: _remindAt,
      linkedEntityType: _linkedEntityType,
      linkedEntityLabel: _linkedEntityLabel,
      onPickReminder: _pickReminderTime,
      onClearReminder: _clearReminder,
      onPickMedia: _pickMedia,
      onPost: _post,
      // Nothing to link yet (a new household): no link button at all.
      onPickLinkedEntity:
          canLink ? () => _pickLinkedEntity(linkSections) : null,
    );
  }
}

class _PinwallComposerNote extends StatelessWidget {
  const _PinwallComposerNote({
    required this.controller,
    required this.autofocus,
    required this.pendingPhotos,
    required this.onRemovePhoto,
    required this.remindAt,
    this.linkedEntityType,
    this.linkedEntityLabel,
    required this.onPickReminder,
    required this.onClearReminder,
    required this.onPickMedia,
    required this.onPost,
    this.onPickLinkedEntity,
  });

  final TextEditingController controller;
  final bool autofocus;
  final List<Uint8List> pendingPhotos;
  final void Function(int index) onRemovePhoto;
  final DateTime? remindAt;
  final String? linkedEntityType;
  final String? linkedEntityLabel;
  final Future<void> Function() onPickReminder;
  final VoidCallback onClearReminder;
  final Future<void> Function() onPickMedia;
  final Future<void> Function() onPost;
  final Future<void> Function()? onPickLinkedEntity;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg =
        dark ? MitlistColors.composerBgDark : MitlistColors.composerBgLight;
    final border = dark
        ? MitlistColors.composerBorderDark
        : MitlistColors.composerBorderLight;
    final pinColor = MitlistTones.of(context).primaryText;
    final textColor = dark
        ? MitlistColors.surfaceSoft.withValues(alpha: 0.9)
        : MitlistColors.pinwallNoteTextLight;
    final hintColor = dark
        ? MitlistColors.surfaceSoft.withValues(alpha: 0.38)
        : MitlistColors.pinwallNoteTextLight.withValues(alpha: 0.45);
    final dividerColor = border.withValues(alpha: dark ? 0.5 : 0.4);
    final pendingCount = pendingPhotos.length;
    final reminderLabel =
        remindAt == null ? null : pinwallReminderLabel(remindAt!, l10n);

    // A plain note-coloured field: the pin and the shadow belong to the
    // board (D-20), and the composer also opens from Home's Quick add.
    return Container(
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              MitlistSpacing.md,
              MitlistSpacing.md,
              MitlistSpacing.md,
              MitlistSpacing.sm,
            ),
            child: TextField(
              controller: controller,
              autofocus: autofocus,
              minLines: 3,
              maxLines: 6,
              textInputAction: TextInputAction.newline,
              style: textTheme.bodyMedium?.copyWith(
                color: textColor,
                height: 1.5,
              ),
              decoration: InputDecoration(
                hintText: l10n.pinwallPostHint,
                hintStyle: textTheme.bodyMedium?.copyWith(
                  color: hintColor,
                  height: 1.5,
                ),
                filled: true,
                fillColor: bg,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          if (pendingPhotos.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                MitlistSpacing.md,
                0,
                MitlistSpacing.md,
                MitlistSpacing.sm,
              ),
              child: SizedBox(
                height: _kPickedPhotoSize,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: pendingPhotos.length,
                  separatorBuilder: (_, __) =>
                      const SizedBox(width: MitlistSpacing.sm),
                  itemBuilder: (context, i) => _PickedPhoto(
                    bytes: pendingPhotos[i],
                    removeLabel: l10n.listItemRemovePhoto,
                    onRemove: () => onRemovePhoto(i),
                  ),
                ),
              ),
            ),
          Divider(height: 1, thickness: 1, color: dividerColor),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: MitlistSpacing.sm,
              vertical: MitlistSpacing.xs,
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: remindAt == null
                      ? l10n.pinwallAddReminder
                      : l10n.pinwallReminderSet(reminderLabel!),
                  icon: Icon(
                    remindAt == null
                        ? Icons.alarm_add_outlined
                        : Icons.alarm_on_outlined,
                    size: 20,
                    color: remindAt == null
                        ? textColor.withValues(alpha: 0.55)
                        : pinColor,
                  ),
                  onPressed: onPickReminder,
                ),
                if (remindAt != null)
                  IconButton(
                    tooltip: l10n.pinwallClearReminder,
                    icon: Icon(
                      Icons.close,
                      size: 18,
                      color: textColor.withValues(alpha: 0.55),
                    ),
                    onPressed: onClearReminder,
                  ),
                if (reminderLabel != null)
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.only(right: MitlistSpacing.xs),
                      child: Text(
                        reminderLabel,
                        style: textTheme.labelSmall?.copyWith(
                          color: pinColor,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                if (onPickLinkedEntity != null)
                  IconButton(
                    tooltip: linkedEntityLabel != null
                        ? l10n.pinwallLinkedTo(linkedEntityLabel!)
                        : l10n.pinwallLinkToChore,
                    icon: Icon(
                      linkedEntityType != null
                          ? Icons.link
                          : Icons.link_outlined,
                      size: 20,
                      color: linkedEntityType != null
                          ? pinColor
                          : textColor.withValues(alpha: 0.55),
                    ),
                    onPressed: onPickLinkedEntity,
                  ),
                IconButton(
                  tooltip: pendingCount == 0
                      ? l10n.pinwallAttachPhoto
                      : l10n.pinwallPhotosAdded(pendingCount),
                  icon: Icon(
                    pendingCount > 0
                        ? Icons.photo_library_outlined
                        : Icons.photo_outlined,
                    size: 20,
                    color: pendingCount > 0
                        ? pinColor
                        : textColor.withValues(alpha: 0.55),
                  ),
                  onPressed: onPickMedia,
                ),
                if (pendingCount > 0)
                  Text(
                    '$pendingCount',
                    style: textTheme.labelSmall?.copyWith(color: pinColor),
                  ),
                Spacer(),
                AppButton(
                  text: l10n.pinwallPinIt,
                  icon: Icon(Icons.push_pin_outlined),
                  onPressed: onPost,
                  variant: AppButtonVariant.ghost,
                  color: AppButtonColor.primary,
                  size: AppButtonSize.sm,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const double _kPickedPhotoSize = 72;

/// A photo picked for the note before it is pinned, with a way to take it
/// off again.
class _PickedPhoto extends StatelessWidget {
  const _PickedPhoto({
    required this.bytes,
    required this.removeLabel,
    required this.onRemove,
  });

  final Uint8List bytes;
  final String removeLabel;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: _kPickedPhotoSize,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.memory(
            bytes,
            fit: BoxFit.cover,
            cacheWidth:
                (_kPickedPhotoSize * MediaQuery.devicePixelRatioOf(context))
                    .round(),
            errorBuilder: (_, __, ___) =>
                ColoredBox(color: scheme.surfaceContainerLow),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: IconButton(
              tooltip: removeLabel,
              onPressed: onRemove,
              icon: DecoratedBox(
                decoration: BoxDecoration(
                  color: MitlistColors.neutral950.withValues(alpha: 0.6),
                  shape: BoxShape.circle,
                ),
                child: const Padding(
                  padding: EdgeInsets.all(2),
                  child: Icon(
                    Icons.close,
                    size: 16,
                    color: MitlistColors.surfaceSoft,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EntityOption {
  final String id;
  final String label;
  const _EntityOption({required this.id, required this.label});
}

/// One kind of thing a note can link to ('list', 'chore', 'expense'), with
/// the household's own.
class _LinkSection {
  const _LinkSection(this.type, this.options);
  final String type;
  final List<_EntityOption> options;
}

/// What the link sheet answered: a thing to link, or remove the link.
class _LinkChoice {
  const _LinkChoice(
      {required String this.type, required _EntityOption this.option});
  const _LinkChoice.remove()
      : type = null,
        option = null;
  final String? type;
  final _EntityOption? option;
}

/// A thing the note can link to, as a plain row; the current link is ticked.
class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
              if (selected)
                Icon(
                  Icons.check,
                  size: 20,
                  color: MitlistTones.of(context).primaryText,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
