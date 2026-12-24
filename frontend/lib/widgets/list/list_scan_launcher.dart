import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../l10n/app_localizations.dart';
import '../../screens/scanner/scan_review_screen.dart';
import '../../screens/scanner/smart_capture_launcher.dart';

/// Takes a photo of a list and opens the check on it with [listId] as the
/// list it goes on. The check reads the photo itself, so it is on screen the
/// moment it is taken.
///
/// The check says what the scan added; this completes when it closes.
Future<void> launchListScan(
  BuildContext context,
  WidgetRef ref, {
  required String groupId,
  required String userId,
  required String listId,
  String? listName,
  ImageSource? source,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final pickedSource =
      source ?? await pickCaptureSource(context, title: l10n.scanSnapYourList);
  if (pickedSource == null || !context.mounted) return;

  final capture =
      await pickSmartCapture(context, source: pickedSource, look: false);
  if (capture == null || !context.mounted) return;

  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => ScanReviewScreen(
        photo: capture.originalBytes,
        groupId: groupId,
        userId: userId,
        targetListId: listId,
        targetListName: listName,
      ),
    ),
  );
}
