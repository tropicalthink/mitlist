import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The accent's fill shade, `colorScheme.primary` (clementine), is too light
/// for text or an icon on a surface: under 3:1 on white. Text and icons take
/// `MitlistTones.of(context).primaryText` (AGENTS.md, Design System).
///
/// Flags `color: …primary` given to a text style (`TextStyle`, a
/// `copyWith` of one) or an icon (`AppIcon`, `Icon`, `IconThemeData`).
/// Fills (a bar, a box, a progress ring) may keep it.
void main() {
  test('no accent fill shade as the colour of text or an icon', () {
    final colour = RegExp(
      r'\b(?:color|iconColor)\s*:\s*(?:[\w.()]+\.)?(?:colorScheme|scheme|cs)\.primary\b',
    );
    const textOrIcon = {
      'TextStyle',
      'copyWith',
      'AppIcon',
      'Icon',
      'IconThemeData',
    };
    final found = <String, List<int>>{};
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (path.startsWith('lib/theme/') || path.startsWith('lib/l10n/')) {
        continue;
      }
      final source = entity.readAsStringSync();
      for (final match in colour.allMatches(source)) {
        if (!textOrIcon.contains(_enclosingCall(source, match.start))) continue;
        final line = '\n'.allMatches(source.substring(0, match.start)).length;
        (found[path] ??= []).add(line + 1);
      }
    }

    final offenders = <String>[
      for (final MapEntry(key: path, value: lines) in found.entries)
        if (lines.length > (_notYetMoved[path] ?? 0))
          '$path:${lines.join(',')} '
              '(${lines.length}, allowed ${_notYetMoved[path] ?? 0})',
    ];
    expect(
      offenders,
      isEmpty,
      reason: 'Use MitlistTones.of(context).primaryText for text and icons '
          'on a surface.',
    );
  });
}

/// The name of the call whose argument list holds [offset]: "AppIcon" for
/// `AppIcon(name: …, color: …)`.
String _enclosingCall(String source, int offset) {
  var depth = 0;
  for (var i = offset - 1; i >= 0; i--) {
    final c = source[i];
    if (c == ')' || c == ']' || c == '}') {
      depth++;
    } else if (c == '(' || c == '[' || c == '{') {
      if (depth == 0) {
        final name = RegExp(r'(\w+)\s*$').firstMatch(source.substring(0, i));
        return c == '(' ? name?.group(1) ?? '' : '';
      }
      depth--;
    }
  }
  return '';
}

/// Files that still colour text or an icon with the fill shade, and how many
/// times. Not legitimate, only not moved yet: a file may not add one, and a
/// file that moves one lowers its count here.
const _notYetMoved = <String, int>{
  'lib/screens/auth/join_landing_screen.dart': 1,
  'lib/screens/auth/welcome_screen.dart': 1,
  'lib/screens/calendar/calendar_screen.dart': 1,
  'lib/screens/home/groups_list_screen.dart': 1,
  'lib/screens/home/household_hub_screen.dart': 1,
  'lib/screens/meal_plans/meal_plan_screen.dart': 1,
  'lib/screens/notifications/notification_preferences_screen.dart': 1,
  'lib/screens/premium/premium_pages.dart': 1,
  'lib/screens/premium/premium_screen.dart': 2,
  'lib/screens/recipes/cook_mode_screen.dart': 4,
  'lib/screens/recipes/recipe_creation_screen.dart': 2,
  'lib/screens/recipes/recipe_detail_screen.dart': 3,
  'lib/screens/recipes/recipes_screen.dart': 2,
  'lib/screens/scanner/scanner_screen.dart': 1,
  'lib/screens/share_target_screen.dart': 1,
  'lib/screens/you/account_screen.dart': 6,
  'lib/screens/you/feature_board_screen.dart': 1,
  'lib/sheets/cost_summary_sheet.dart': 1,
  'lib/sheets/expense_creation_sheet.dart': 2,
  'lib/sheets/pinwall_note_editor_sheet.dart': 1,
  'lib/sheets/recipe_add_to_cookbook_sheet.dart': 1,
  'lib/sheets/supporter_sheet.dart': 2,
  'lib/widgets/home_widget_preview.dart': 2,
  'lib/widgets/list/list_all_done_panel.dart': 1,
  'lib/widgets/store_picker_sheet.dart': 1,
  'lib/widgets/supporter_badge.dart': 1,
};
