import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/api_config.dart';
import '../../l10n/app_localizations.dart';
import '../../widgets/app_toast.dart';
import 'scan_review_screen.dart';

/// The check as it stands, kept on the device until it is added or left: a
/// phone closes an app or a tab that uses much memory, and the work done in it
/// would be gone. Without the photo, which is too much to write each time.
abstract final class UnfinishedScan {
  static String _key(String userId) =>
      '${ApiConfig.unfinishedScanPrefix}$userId';

  /// Nobody goes shopping with yesterday's scan.
  static const _keepFor = Duration(days: 1);

  static Future<void> keep({
    required String userId,
    required String groupId,
    required String? listId,
    required int count,
    required List<Object?> sheets,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key(userId),
        jsonEncode({
          'group': groupId,
          'list': listId,
          'count': count,
          'at': clock.now().millisecondsSinceEpoch,
          'sheets': sheets,
        }));
  }

  static Future<void> drop(String userId) async =>
      (await SharedPreferences.getInstance()).remove(_key(userId));

  /// Says once, on the screen the check was opened from, that there is one
  /// left, and opens it again. Whether it did.
  static Future<bool> offer(
    BuildContext context, {
    required String userId,
    required String groupId,
    String? listId,
    String? listName,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final kept = prefs.getString(_key(userId));
    if (kept == null || !context.mounted) return false;
    final int count;
    final List<Object?> sheets;
    try {
      final scan = jsonDecode(kept) as Map<String, dynamic>;
      if (scan['group'] != groupId || scan['list'] != listId) return false;
      final at = DateTime.fromMillisecondsSinceEpoch(scan['at'] as int);
      unawaited(prefs.remove(_key(userId)));
      if (clock.now().difference(at) > _keepFor) return false;
      count = scan['count'] as int;
      sheets = scan['sheets'] as List;
    } catch (_) {
      // Written by another version of the app.
      unawaited(prefs.remove(_key(userId)));
      return false;
    }
    final l10n = AppLocalizations.of(context)!;
    final navigator = Navigator.of(context);
    AppToast.info(
      context,
      l10n.scanReviewNotAddedYet(count),
      duration: AppToast.undoDuration,
      actionLabel: l10n.commonOpen,
      onAction: () => navigator.push<void>(MaterialPageRoute(
        builder: (_) => ScanReviewScreen(
          unfinished: sheets,
          groupId: groupId,
          userId: userId,
          targetListId: listId,
          targetListName: listName,
        ),
      )),
    );
    return true;
  }
}
