import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

/// Remembers whether the in-app notification offer has been answered, so a
/// user who said "not now" is asked exactly once and never nagged.
class PushPromptStore {
  static const key = 'push_prompt_decided';

  static Future<bool> isDecided() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(key) ?? false;
  }

  static Future<void> markDecided() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, true);
  }
}
