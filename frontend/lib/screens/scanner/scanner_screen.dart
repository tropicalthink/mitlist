import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../providers/auth_provider.dart' show authServiceProviderAsync;
import '../../providers/list_provider.dart' show grocerySeedProvider;
import '../../theme/spacing.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../l10n/app_localizations.dart';
import 'scan_review_screen.dart';
import 'smart_capture_launcher.dart';
import 'unfinished_scan.dart';

class ScannerScreen extends ConsumerStatefulWidget {
  /// Pass the current household group id to enable grocery-pipeline mode.
  final String? groupId;
  final String? userId;

  const ScannerScreen({super.key, this.groupId, this.userId});

  @override
  ConsumerState<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends ConsumerState<ScannerScreen> {
  String? _error;

  @override
  void initState() {
    super.initState();
    ref.read(grocerySeedProvider);
    unawaited(_offerUnfinished());
  }

  Future<void> _offerUnfinished() async {
    final groupId = widget.groupId;
    final userId = widget.userId ??
        (await ref.read(authServiceProviderAsync.future)).cachedMe?.id;
    if (groupId == null || userId == null || !mounted) return;
    await UnfinishedScan.offer(context, userId: userId, groupId: groupId);
  }

  /// Takes a photo and opens the check, which reads it.
  Future<void> _scanGroceryList(ImageSource source) async {
    final l10n = AppLocalizations.of(context)!;
    final groupId = widget.groupId;
    if (groupId == null) return;

    final capture =
        await pickSmartCapture(context, source: source, look: false);
    if (capture == null || !mounted) return;
    try {
      // The global scanner route does not carry a user id. Resolve it from the
      // authenticated session only when a scan is actually launched, from the
      // saved profile first: scanning is on-device and must not need the
      // network just to learn who is signed in.
      final userId = widget.userId ?? await _currentUserId();
      if (!mounted) return;
      setState(() => _error = null);
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ScanReviewScreen(
            photo: capture.originalBytes,
            groupId: groupId,
            userId: userId,
          ),
        ),
      );
    } catch (e, stack) {
      debugPrint('grocery scan failed: $e\n$stack');
      if (!mounted) return;
      setState(() => _error = l10n.scanCouldNotProcess);
    }
  }

  Future<String> _currentUserId() async {
    final auth = await ref.read(authServiceProviderAsync.future);
    return auth.cachedMe?.id ?? (await auth.getMe()).id;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.scannerAppBarTitle,
        showStandardActions: false,
        leading: IconButton(
          icon: AppIcon(name: 'arrowLeft'),
          tooltip: l10n.commonBack,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      // One sentence and the two ways to give it a photo. A store card and a
      // hint card promising receipts, recipes and chores (this screen reads
      // shopping lists only) came first, then a sheet asking camera or
      // gallery.
      body: ListView(
        padding: const EdgeInsets.all(MitlistSpacing.md),
        children: [
          Text(
            l10n.scannerListHint,
            style: textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: MitlistSpacing.lg),
          if (widget.groupId != null) ...[
            AppButton(
              text: l10n.scannerTakePhoto,
              size: AppButtonSize.lg,
              icon: AppIcon(
                name: 'camera',
                color: Theme.of(context).colorScheme.onPrimary,
              ),
              onPressed: () => _scanGroceryList(ImageSource.camera),
            ),
            const SizedBox(height: MitlistSpacing.sm),
            AppButton(
              text: l10n.scannerChooseFromGallery,
              size: AppButtonSize.lg,
              variant: AppButtonVariant.outline,
              color: AppButtonColor.neutral,
              onPressed: () => _scanGroceryList(ImageSource.gallery),
            ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: MitlistSpacing.md),
              child: Text(
                _error!,
                style: textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
                textAlign: TextAlign.center,
              ),
            ),
        ],
      ),
    );
  }
}
