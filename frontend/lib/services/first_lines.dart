import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/list_models.dart';
import '../widgets/list/list_composer_bar.dart' show SuggestionPicker;
import 'scan/household_suggestion_engine.dart';

/// The lines typed into the first list before it exists on the server
/// (D-79): a first launch opens the list at once and makes the guest account
/// and the household behind it. Kept on the device, so lines typed offline or
/// before the app was closed still reach the list once it exists.
abstract final class ColdStartLines {
  static const key = 'cold_start_pending_lines';

  /// The user id of the guest the lines were typed for, once it exists.
  static const ownerKey = 'cold_start_pending_lines_owner';

  /// Records that the lines are [userId]'s: the guest made for them exists,
  /// so a later launch signed in as them may finish what a kill cut short,
  /// and nobody else's list takes them.
  static Future<void> own(String userId) async =>
      (await SharedPreferences.getInstance()).setString(ownerKey, userId);

  /// The person headed for an invite or their own account: the lines are no
  /// longer that guest's to put on a list.
  static Future<void> disown() async =>
      (await SharedPreferences.getInstance()).remove(ownerKey);

  static Future<String?> owner() async =>
      (await SharedPreferences.getInstance()).getString(ownerKey);

  /// The lines [userId]'s new household may take: theirs, or typed before
  /// anyone had an account here.
  static Future<List<String>> readFor(String? userId) async {
    final of = await owner();
    return of == null || of == userId ? read() : const [];
  }

  /// Every line has reached a list.
  static Future<void> done() async {
    await write(const []);
    await disown();
  }

  static Future<List<String>> read() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(key) ?? const [];
  }

  static Future<void> write(List<String> lines) async {
    final prefs = await SharedPreferences.getInstance();
    if (lines.isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setStringList(key, lines);
    }
  }
}

/// The cold start's add line itself, which the list goes on with: the same
/// field (by its key), words and focus. A field of the list's own would open
/// a new connection to the keyboard, and letters typed while that happens
/// are lost, in a browser for good.
class HandedAddLine {
  final key = GlobalKey(debugLabel: 'first list add line');
  final text = TextEditingController();
  final focus = FocusNode();
  final picker = SuggestionPicker();
  final tapGroup = Object();
  bool _taken = false;
  bool _disposed = false;

  /// The list's from here on, to dispose too; false when it is gone already.
  bool take() => !_disposed && (_taken = true);

  /// The cold start is done with it.
  void leave() {
    if (!_taken) dispose();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    text.dispose();
    focus.dispose();
    picker.dispose();
  }
}

/// What the first list screen picks up when the cold start hands over: the
/// lines typed before the list existed (already written to it by
/// [writeFirstLines], so the list opens with them; it recognises and
/// pictures them like any other) and what was still in the add line.
class ColdStartHandoff {
  const ColdStartHandoff({
    required this.listId,
    this.lines = const [],
    this.itemIds = const [],
    this.composerText = '',
    this.list,
    this.items = const [],
    this.suggestions,
    this.addLine,
    this.editItemId,
  });

  /// The line whose words were tapped before the list could edit it: the
  /// list opens with it being edited.
  final String? editItemId;

  /// The add line, moved over as it is; the list makes its own without one.
  final HandedAddLine? addLine;

  final String listId;

  /// What was being suggested for [composerText]: the list goes on from it,
  /// so the lines under the add line do not blink at the hand-over.
  final HouseholdSuggestionEngine? suggestions;

  /// The list and its rows as written, read right before the hand-over: the
  /// list screen shows them on its first frame (title, lines, the shopping
  /// list's staples, the add line's focus) instead of a blank body until its
  /// own read answers. On the web that read takes long enough to flash.
  final ItemList? list;
  final List<ListItem> items;

  /// Lines still to add through the list's own add path.
  final List<String> lines;

  /// Lines already written to the list (the cold start writes them before
  /// it hands over, so the list opens with them on its first frame); the
  /// list recognises them.
  final List<String> itemIds;
  final String composerText;
}

/// Set right before the cold start signs the new guest in; the list screen
/// for [ColdStartHandoff.listId] takes it once.
final coldStartHandoffProvider =
    StateProvider<ColdStartHandoff?>((ref) => null);

/// Where the cold start lands: the list, with nothing sliding in (the screen
/// already looked like it).
String firstListPath(String listId) =>
    '/lists/${Uri.encodeComponent(listId)}?add=1&start=1';
