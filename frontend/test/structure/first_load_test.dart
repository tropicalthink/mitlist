import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../support/first_download.dart';

void main() {
  final first = reachedOnWeb('lib/main.dart');
  // Behind the first list, and at once for whoever is signed in.
  final rest = reachedOnWeb('lib/first/the_rest.dart');

  String path(Map<String, String> reached, String file) {
    final steps = <String>[];
    for (var at = file; at.isNotEmpty; at = reached[at]!) {
      steps.add(at);
    }
    return steps.reversed.join('\n  -> ');
  }

  test('the walks find the first list and the app', () {
    expect(first, contains('lib/screens/auth/cold_start_screen.dart'));
    expect(first, contains('lib/first/rest_deferred.dart'));
    expect(first, isNot(contains('lib/first/rest_direct.dart')));
    expect(rest, contains('lib/router.dart'));
    expect(rest, contains('lib/screens/lists/list_detail_screen.dart'));
    expect(rest, contains('lib/pages/app_pages_deferred.dart'));
    expect(rest, isNot(contains('lib/pages/app_pages_direct.dart')));
  });

  test('the first list is drawn with these packages', () {
    // Each of the others is asked for behind it. One more here is a decision:
    // every first visit waits for it.
    expect({
      for (final file in first.keys)
        if (file.startsWith('package:'))
          file.substring('package:'.length, file.indexOf('/')),
    }, {
      'flutter', 'flutter_riverpod', 'shared_preferences', 'intl', //
      'web', 'clock', 'uuid', 'flutter_localizations', 'flutter_web_plugins',
    });
  });

  for (final file in [
    'lib/first/the_rest.dart',
    'lib/app_running.dart',
    'lib/router.dart',
    'lib/screens/auth/cold_start_household.dart',
    'lib/screens/lists/list_detail_screen.dart',
    'lib/services/api_client.dart',
    'lib/services/scan/grocery_suggestion_service.dart',
    'lib/storage/app_database.dart',
    'lib/l10n/web/words_en.dart',
  ]) {
    test('$file comes behind the first list', () {
      expect(File(file).existsSync(), isTrue, reason: 'renamed?');
      expect(first.containsKey(file), isFalse,
          reason: first.containsKey(file) ? path(first, file) : '');
    });
  }

  for (final file in [
    'lib/screens/money/expenses_screen.dart',
    'lib/screens/chores/chores_screen.dart',
    'lib/screens/recipes/recipe_creation_screen.dart',
    'lib/screens/you/account_screen.dart',
    'lib/screens/calendar/calendar_screen.dart',
    'lib/screens/pinwall/pinwall_board_screen.dart',
    'lib/screens/scanner/scan_review_view.dart',
    'lib/screens/scanner/smart_capture_flow.dart',
    'lib/services/read_tabs_ahead.dart',
    'lib/services/scan/scan_engine.dart',
    'lib/services/scan/web/scan_worker.dart',
    'lib/utils/recipe_inference.dart',
    // Every chore there is, in five languages.
    'lib/utils/chore_catalog.dart',
    // What a cleaning plan does to the kept chores (utils/cleaning_part.dart).
    'lib/utils/cleaning_entries.dart',
    'lib/models/cleaning_models.dart',
    // Home screen widgets, which no browser has.
    'lib/screens/you/widgets_screen.dart',
    'lib/widgets/home_widget_preview.dart',
    // The Google mark is drawn (widgets/google_logo.dart).
    'package:flutter_svg/flutter_svg.dart',
    'package:vector_graphics/vector_graphics.dart',
    'package:xml/xml.dart',
    'package:lottie/lottie.dart',
  ]) {
    test('$file loads on its own', () {
      expect(file.startsWith('package:') || File(file).existsSync(), isTrue,
          reason: 'renamed?');
      for (final reached in [first, rest]) {
        expect(reached.containsKey(file), isFalse,
            reason: reached.containsKey(file) ? path(reached, file) : '');
      }
    });
  }

  // The squirrel sits on the first screen (welcome), its player does not:
  // the still drawing stands until package:lottie has been fetched.
  test('the squirrel\'s player loads on its own', () {
    expect(rest, contains('lib/widgets/brand/squirrel_motion.dart'));
    expect(rest, contains('lib/widgets/brand/squirrel_player_deferred.dart'));
    for (final file in [
      'lib/widgets/brand/squirrel_lottie.dart',
      'lib/widgets/brand/squirrel_player_direct.dart',
      'package:lottie/lottie.dart',
    ]) {
      expect(rest.containsKey(file), isFalse,
          reason: rest.containsKey(file) ? path(rest, file) : '');
    }
  });
}
