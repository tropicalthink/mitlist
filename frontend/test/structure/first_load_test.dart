import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What someone who opens a link waits for: `main.dart.js` holds every
/// library reached from main.dart without a `deferred` import. This walks
/// those imports as the web build sees them, so one import added in the wrong
/// place fails here and not as a slower first load nobody notices.
Map<String, String> reachedOnWeb(String entry) {
  final reachedFrom = <String, String>{entry: ''};
  final queue = [entry];
  final directive = RegExp(
      r"^(?:import|export|part)\s+('[^']+'(?:\s+if\s*\([^)]*\)\s*'[^']+')*)([^;]*);",
      multiLine: true);
  while (queue.isNotEmpty) {
    final file = queue.removeLast();
    if (file.startsWith('package:')) continue;
    for (final m in directive.allMatches(File(file).readAsStringSync())) {
      if (m[2]!.contains('deferred as')) continue;
      final uris = RegExp(r"'([^']+)'").allMatches(m[1]!).map((u) => u[1]!);
      final onWeb =
          RegExp(r"dart\.library\.(?:js_interop|js_util|html)\)\s*'([^']+)'")
              .firstMatch(m[1]!);
      final uri = onWeb?[1] ?? uris.first;
      if (uri.startsWith('dart:')) continue;
      final target = uri.startsWith('package:mitlist/')
          ? 'lib/${uri.substring('package:mitlist/'.length)}'
          : uri.startsWith('package:')
              ? uri
              : File(file).parent.uri.resolve(uri).path;
      if (reachedFrom.containsKey(target)) continue;
      reachedFrom[target] = file;
      queue.add(target);
    }
  }
  return reachedFrom;
}

void main() {
  final reached = reachedOnWeb('lib/main.dart');

  String path(String file) {
    final steps = <String>[];
    for (var at = file; at.isNotEmpty; at = reached[at]!) {
      steps.add(at);
    }
    return steps.reversed.join('\n  -> ');
  }

  test('the walk finds the app', () {
    expect(reached, contains('lib/router.dart'));
    expect(reached, contains('lib/screens/lists/list_detail_screen.dart'));
    expect(reached, contains('lib/pages/app_pages_deferred.dart'));
    expect(reached, isNot(contains('lib/pages/app_pages_direct.dart')));
  });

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
      expect(reached.containsKey(file), isFalse,
          reason: reached.containsKey(file) ? path(file) : '');
    });
  }

  // The squirrel sits on the first screen (welcome), its player does not:
  // the still drawing stands until package:lottie has been fetched.
  test('the squirrel\'s player loads on its own', () {
    expect(reached, contains('lib/widgets/brand/squirrel_motion.dart'));
    expect(
        reached, contains('lib/widgets/brand/squirrel_player_deferred.dart'));
    for (final file in [
      'lib/widgets/brand/squirrel_lottie.dart',
      'lib/widgets/brand/squirrel_player_direct.dart',
      'package:lottie/lottie.dart',
    ]) {
      expect(reached.containsKey(file), isFalse,
          reason: reached.containsKey(file) ? path(file) : '');
    }
  });
}
