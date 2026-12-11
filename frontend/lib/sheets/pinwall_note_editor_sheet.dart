import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../l10n/app_localizations.dart';
import '../models/pinwall_models.dart';
import '../providers/pinwall_provider.dart';
import '../screens/pinwall/pinwall_board_layout.dart';
import '../services/background_uploads.dart';
import '../theme/animations.dart';
import '../theme/colors.dart';
import '../theme/spacing.dart';
import '../utils/haptics.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/chip.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_toast.dart';
import '../widgets/pinwall/pinwall_photo_upload.dart';

/// Asks before deleting a note, then deletes it offline-first: it leaves the
/// cache at once and the server delete goes out with the next drain. Shared
/// by the Home card's menu and the editor, the board's only way to a note.
/// Resolves true when the note was deleted.
Future<bool> confirmDeletePinwallNote(
  BuildContext context,
  WidgetRef ref, {
  required String groupId,
  required String postId,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final confirmed = await showAppDialog<bool>(
    context: context,
    title: l10n.pinwallDeleteNote,
    body: Text(l10n.pinwallDeleteNoteBody),
    // The dialog is pushed on the root navigator, but Home sits inside a
    // shell branch with its own: popping the nearest one would tear Home off
    // its branch and leave the dialog unanswered.
    actions: [
      AppButton(
        text: l10n.commonCancel,
        variant: AppButtonVariant.outline,
        onPressed: () => Navigator.of(context, rootNavigator: true).pop(false),
      ),
      const SizedBox(width: MitlistSpacing.sm),
      AppButton(
        text: l10n.commonDelete,
        color: AppButtonColor.error,
        onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
      ),
    ],
  );
  if (confirmed != true) return false;
  unawaited(Haptics.light());
  final repo = await ref.read(pinwallRepositoryProvider.future);
  await repo.deletePostOfflineFirst(groupId, postId);
  repo.noteLocalWrite();
  return true;
}

/// Bottom-sheet editor for an existing pinwall note: rewrite the text, pick a
/// sticky-note color, add photos and, on the free board, choose the card
/// size. A note's one way to its actions, on Home as on the board. Saves
/// offline-first through [PinwallRepository.updatePostOfflineFirst]; other
/// members see the change via the pinwall:post_updated broadcast.
Future<void> showPinwallNoteEditorSheet(
  BuildContext context, {
  required String groupId,
  required PinwallPost post,
  Future<List<XFile>> Function()? pickImages,
}) {
  final l10n = AppLocalizations.of(context)!;
  return showAppBottomSheet<void>(
    context: context,
    title: l10n.pinwallEditNote,
    body: _PinwallNoteEditorBody(
      groupId: groupId,
      post: post,
      pickImages: pickImages,
    ),
  );
}

class _PinwallNoteEditorBody extends ConsumerStatefulWidget {
  const _PinwallNoteEditorBody({
    required this.groupId,
    required this.post,
    this.pickImages,
  });

  final String groupId;
  final PinwallPost post;

  /// Picks photos for the note; the gallery's multi-picker by default.
  final Future<List<XFile>> Function()? pickImages;

  @override
  ConsumerState<_PinwallNoteEditorBody> createState() =>
      _PinwallNoteEditorBodyState();
}

class _PinwallNoteEditorBodyState
    extends ConsumerState<_PinwallNoteEditorBody> {
  late final TextEditingController _controller;
  String? _color;
  late String _size;
  bool _isSaving = false;

  /// Photos added from this editor, uploading behind it.
  int _photosAdded = 0;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.post.content);
    _controller.addListener(_onTextChanged);
    _color = widget.post.color;
    _size = widget.post.size ?? 'medium';
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  // Re-evaluate the save button's enabled state as the text changes.
  void _onTextChanged() => setState(() {});

  String _colorLabel(AppLocalizations l10n, String name) {
    return switch (name) {
      'yellow' => l10n.pinwallColorYellow,
      'peach' => l10n.pinwallColorPeach,
      'mint' => l10n.pinwallColorMint,
      'sky' => l10n.pinwallColorSky,
      'blush' => l10n.pinwallColorBlush,
      'lavender' => l10n.pinwallColorLavender,
      _ => name,
    };
  }

  String _sizeLabel(AppLocalizations l10n, String name) {
    return switch (name) {
      'small' => l10n.pinwallNoteSizeSmall,
      'large' => l10n.pinwallNoteSizeLarge,
      _ => l10n.pinwallNoteSizeMedium,
    };
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context)!;
    final content = _controller.text.trim();
    if (content.isEmpty || _isSaving) return;
    unawaited(Haptics.light());
    setState(() => _isSaving = true);
    try {
      final repo = await ref.read(pinwallRepositoryProvider.future);
      await repo.updatePostOfflineFirst(
        widget.groupId,
        widget.post.id,
        content: content,
        color: _color ?? '',
        // A medium pick maps to the server default, so store it as "no
        // explicit choice" rather than pinning the note to medium forever.
        size: _size == 'medium' ? '' : _size,
      );
      repo.noteLocalWrite();
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() => _isSaving = false);
        AppToast.error(context, l10n.pinwallCouldNotSaveNote);
      }
    }
  }

  /// Photos go on the note at once and upload behind it, like a new note's.
  Future<void> _addPhotos() async {
    unawaited(Haptics.light());
    final pick = widget.pickImages ?? () => ImagePicker().pickMultiImage();
    final files = await pick();
    if (files.isEmpty || !mounted) return;
    final photos = <PickedPinwallPhoto>[
      for (final f in files) (file: f, bytes: await f.readAsBytes()),
    ];
    if (!mounted) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final uploads = ref.read(backgroundUploadsProvider);
    final repo = await ref.read(pinwallRepositoryProvider.future);
    uploadPinwallPhotos(
      container: container,
      uploads: uploads,
      repo: repo,
      groupId: widget.groupId,
      postId: widget.post.id,
      photos: photos,
    );
    if (mounted) setState(() => _photosAdded += photos.length);
  }

  Future<void> _delete() async {
    final deleted = await confirmDeletePinwallNote(
      context,
      ref,
      groupId: widget.groupId,
      postId: widget.post.id,
    );
    if (deleted && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final paletteByName = dark
        ? MitlistColors.notePaletteByNameDark
        : MitlistColors.notePaletteByName;
    final canSave = _controller.text.trim().isNotEmpty && !_isSaving;
    // Size only changes a note's footprint on the free board; a phone shows
    // every note at full width.
    final showSize = MediaQuery.sizeOf(context).shortestSide >=
        BoardLayout.freeBoardMinShortestSide;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _controller,
          autofocus: true,
          minLines: 3,
          maxLines: 6,
          maxLength: 2000,
          textInputAction: TextInputAction.newline,
          style: textTheme.bodyMedium?.copyWith(height: 1.5),
          decoration: InputDecoration(
            hintText: l10n.pinwallPostHint,
            counterText: '',
          ),
        ),
        const SizedBox(height: MitlistSpacing.md),
        Text(
          l10n.pinwallNoteColor,
          style: textTheme.labelMedium?.copyWith(
            color: scheme.onSurfaceVariant,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: MitlistSpacing.sm),
        // Wraps: seven 44dp swatches do not fit a 360dp phone in one row.
        Wrap(
          spacing: MitlistSpacing.xs,
          runSpacing: MitlistSpacing.xs,
          children: [
            for (final name in kPinwallNoteColors)
              _ColorSwatch(
                color: paletteByName[name]!,
                label: _colorLabel(l10n, name),
                selected: _color == name,
                onTap: () {
                  unawaited(Haptics.selection());
                  setState(() => _color = name);
                },
              ),
          ],
        ),
        if (showSize) ...[
          const SizedBox(height: MitlistSpacing.md),
          Text(
            l10n.pinwallNoteSize,
            style: textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: MitlistSpacing.sm),
          Wrap(
            spacing: MitlistSpacing.sm,
            runSpacing: MitlistSpacing.sm,
            children: [
              for (final name in kPinwallNoteSizes)
                AppChip(
                  label: _sizeLabel(l10n, name),
                  selected: _size == name,
                  onSelected: (_) {
                    unawaited(Haptics.selection());
                    setState(() => _size = name);
                  },
                ),
            ],
          ),
        ],
        const SizedBox(height: MitlistSpacing.md),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: AppButton(
            text: _photosAdded == 0
                ? l10n.pinwallAddPhotoMenu
                : l10n.pinwallPhotosAdded(_photosAdded),
            icon: Icon(
              _photosAdded == 0 ? Icons.photo_outlined : Icons.check,
            ),
            variant: AppButtonVariant.ghost,
            size: AppButtonSize.sm,
            onPressed: _isSaving ? null : _addPhotos,
          ),
        ),
        const SizedBox(height: MitlistSpacing.lg),
        AppButton(
          text: l10n.commonSave,
          isLoading: _isSaving,
          onPressed: canSave ? _save : null,
        ),
        const SizedBox(height: MitlistSpacing.sm),
        AppButton(
          text: l10n.pinwallDeleteNote,
          variant: AppButtonVariant.ghost,
          color: AppButtonColor.error,
          onPressed: _isSaving ? null : _delete,
        ),
      ],
    );
  }
}

class _ColorSwatch extends StatelessWidget {
  const _ColorSwatch({
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Tooltip(
        message: label,
        child: GestureDetector(
          onTap: onTap,
          // 44dp touch target around the visible 32dp swatch.
          child: Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            child: AnimatedContainer(
              duration: MitlistAnimations.micro,
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? scheme.primary : MitlistColors.borderSubtle,
                  width: selected ? 3 : 1.5,
                ),
              ),
              child: selected
                  ? Icon(Icons.check, size: 16, color: scheme.primary)
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}
