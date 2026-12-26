import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The app draws each of these things in one place. A second one made by hand
/// in a screen looks nearly the same, and that is how there came to be four of
/// some. Whoever needs something the shared one cannot do changes that.
void main() {
  final sources = {
    for (final f in Directory('lib').listSync(recursive: true))
      if (f is File &&
          f.path.endsWith('.dart') &&
          !f.path.startsWith('lib/l10n/') &&
          !f.path.startsWith('lib/moments/moments_page'))
        f.path: f.readAsStringSync(),
  };

  /// Files with [pattern], but for those in [but].
  List<String> found(String pattern, {List<String> but = const []}) => [
        for (final MapEntry(key: path, value: text) in sources.entries)
          if (!but.any(path.startsWith) && RegExp(pattern).hasMatch(text)) path,
      ];

  // The chores draw their own rows and menus (their screen, their rules).
  const chores = [
    'lib/screens/chores/',
    'lib/widgets/chores/',
    'lib/sheets/chore_',
  ];

  test('adding is AddButton', () {
    expect(found(r'FloatingActionButton(\.extended)?\('), isEmpty);
  });

  test('a count on an icon is CountBadge', () {
    expect(found(r'(?<![A-Za-z])Badge(\.count)?\('), isEmpty);
  });

  test('the way back is MitlistBackButton', () {
    expect(
      found(r"'(arrowLeft|chevronLeft)'|(?<![A-Za-z])BackButton\(", but: [
        'lib/widgets/mitlist_app_bar.dart',
        'lib/widgets/icons.dart',
        // Earlier and later, not back.
        'lib/widgets/period_bar.dart',
        'lib/widgets/board/board_page_sheet.dart',
        // Has to look like web/first_list.js.
        'lib/screens/auth/cold_start_screen.dart',
        // White on the camera's picture.
        'lib/screens/scanner/live_smart_capture_screen.dart',
      ]),
      isEmpty,
    );
  });

  test('a page that could not load is LoadErrorState', () {
    expect(
      found(r'commonRetry', but: [
        ...chores,
        'lib/widgets/load_error_state.dart',
        // One part of a page that is otherwise there: a line with Retry.
        'lib/widgets/hub/',
        'lib/sheets/group_settings_sheet.dart',
        'lib/sheets/expense_creation_sheet.dart',
        'lib/screens/you/shared_calendars_screen.dart',
        'lib/screens/you/account_screen.dart',
        // A receipt's photo that did not upload.
        'lib/screens/money/widgets/expense_timeline_body.dart',
        // Steps of signing in.
        'lib/screens/auth/',
        'lib/screens/you/handover_code_screen.dart',
      ]),
      isEmpty,
    );
  });

  test('a row that does something is LinkRow', () {
    expect(
      found(r'(?<![A-Za-z])ListTile\(', but: [
        ...chores,
        // A person, with their badge and menu.
        'lib/sheets/group_settings_sheet.dart',
      ]),
      isEmpty,
    );
  });

  test('how many servings is ServingsStepper', () {
    expect(
        found("addCircleOutline'", but: ['lib/widgets/icons.dart']), isEmpty);
  });

  test('a menu says its entries in words, without pictures', () {
    expect(
      found(r'PopupMenuItem(<[^>]*>)?\([^;]{0,160}?child: Row\(', but: chores),
      isEmpty,
    );
  });

  test('money is written in the app\'s own fonts', () {
    expect(found("'monospace'|JetBrains|SpaceMono"), isEmpty);
  });
}
