import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../l10n/app_localizations.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_toast.dart';

/// Whether sharing goes through a browser, which may have no share menu.
@visibleForTesting
bool debugShareInBrowser = kIsWeb;

/// Hands [text] (or [uri]) to the device's share menu, with [files] beside it.
///
/// Firefox and Chrome on Linux have no share menu, and any browser refuses
/// one opened too long after the tap. The plugin's own way out then is to
/// download the picture or start an email, and the link is lost either way.
/// Here the message is copied and the person told so; where the browser
/// refuses that too, it is shown to copy by hand.
Future<void> shareText(
  BuildContext context, {
  String? text,
  Uri? uri,
  String? subject,
  String? title,
  List<XFile>? files,
  Rect? sharePositionOrigin,
}) async {
  ShareParams params({List<XFile>? files}) => ShareParams(
        text: text,
        uri: uri,
        subject: subject,
        title: title,
        files: files,
        sharePositionOrigin: sharePositionOrigin,
        downloadFallbackEnabled: false,
        mailToFallbackEnabled: false,
      );
  if (!debugShareInBrowser) {
    await SharePlus.instance.share(params(files: files));
    return;
  }
  // A browser that shares words but not pictures still gets the words.
  for (final attached in [if (files != null && files.isNotEmpty) files, null]) {
    try {
      await SharePlus.instance.share(params(files: attached));
      return;
    } catch (_) {
      // No share menu for this: the next way is tried.
    }
  }
  final message = text ?? uri.toString();
  try {
    await Clipboard.setData(ClipboardData(text: message));
    if (!context.mounted) return;
    AppToast.success(context, AppLocalizations.of(context)!.shareCopied);
  } catch (_) {
    if (!context.mounted) return;
    await showAppDialog<void>(
      context: context,
      title: AppLocalizations.of(context)!.shareCopyByHand,
      body: SelectableText(message),
    );
  }
}
