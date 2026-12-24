// What the app makes of the recipe photos in a run of read.dart:
//   dart run tool/scan_bar/recipes.dart <run.json> [more runs] [--holdout]
// scored against test/fixtures/scan_bar/recipes.json.
import 'dart:convert';
import 'dart:io';

import 'package:mitlist/services/scan/recipe_text_parser.dart';

import 'score.dart' show ocrLines;
import 'scoring.dart';

bool _like(String a, String b) => nameSimilarity(a, b) >= 0.8;

void main(List<String> arguments) {
  final truth = (jsonDecode(
              File('test/fixtures/scan_bar/recipes.json').readAsStringSync())
          as Map<String, dynamic>)[
      arguments.contains('--holdout') ? 'holdout' : 'recipes'] as List<dynamic>;
  for (final path in arguments.where((a) => !a.startsWith('--'))) {
    final pages = (jsonDecode(File(path).readAsStringSync())
        as Map<String, dynamic>)['pages'] as Map<String, dynamic>;
    var titles = 0, found = 0, exact = 0, of = 0, extra = 0;
    for (final recipe in truth.cast<Map<String, dynamic>>()) {
      final page = pages[recipe['id']] as Map<String, dynamic>?;
      if (page == null) continue;
      final draft = const RecipeTextParser().parse(ocrLines(page));
      if (arguments.contains('--show') && !arguments.contains('--holdout')) {
        stdout.writeln('#${recipe['id']}\n  title ${draft.title}\n  '
            '${draft.ingredients.join('\n  ')}\n  -> ${draft.steps.join('\n  -> ')}');
      }
      if (_like(draft.title ?? '', recipe['title'] as String)) titles++;
      final left = [...draft.ingredients];
      for (final line in (recipe['ingredients'] as List).cast<String>()) {
        of++;
        final at = left.indexWhere((got) => _like(got, line));
        if (at < 0) continue;
        found++;
        if (plainLine(left.removeAt(at)) == plainLine(line)) exact++;
      }
      extra += left.length;
    }
    stdout.writeln('$path: titles $titles/${truth.length}, '
        'ingredients $found/$of, exact $exact/$of, extra $extra');
  }
}
