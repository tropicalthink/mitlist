// Scale harness (plans/064): the smart features on a two-year household.
// Resolves and suggests every word of the English gold set with the real
// words, on an empty household and on the two-year fixture
// (8,000 purchases feeding the household prior). Prints PERF lines: median,
// p95 and max per word. Debug build, ada: compare runs, not phones.
// Run with `flutter test test/perf/scale_smart_test.dart`.

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show ApplyInterceptor, DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/household_prior_service.dart';
import 'package:mitlist/services/learning_service.dart';
import 'package:mitlist/services/restock_service.dart';
import 'package:mitlist/services/scan/canonical_resolver_service.dart';
import 'package:mitlist/services/scan/grocery_suggestion_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/words.dart';
import 'perf_probe.dart';
import 'scale/two_year_household.dart';

String _stats(List<int> micros) {
  final sorted = [...micros]..sort();
  int at(double q) => sorted[((sorted.length - 1) * q).round()] ~/ 1000;
  return 'median ${at(0.5)} ms, p95 ${at(0.95)} ms, max ${at(1)} ms';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('scale: smart features on a two-year household', () async {
    final words = [
      for (final line
          in File('test/fixtures/resolution_gold.jsonl').readAsLinesSync())
        if (line.trim().isNotEmpty && !line.startsWith('#'))
          (jsonDecode(line) as Map<String, dynamic>)['text'] as String,
    ];
    final queries = QueryCounter();
    final db = AppDatabase(DatabaseConnection(
        NativeDatabase.memory().interceptWith(queries),
        closeStreamsSynchronously: true));
    addTearDown(db.close);
    attachWords(db);
    await H.seed(db);
    // Wired as in the app (grocery_provider.dart): one prior for both.
    final prior = HouseholdPriorService(db);
    final resolver = CanonicalResolverService(db, prior: prior);
    final suggestions = GrocerySuggestionService(db, prior: prior);

    for (final (label, household) in [
      ('warm-up', 'empty-household'),
      ('empty household', 'empty-household'),
      ('two years', H.groupId),
    ]) {
      queries.reset();
      final resolve = <int>[];
      final suggest = <int>[];
      final typing = <int>[];
      for (final word in words) {
        final watch = Stopwatch()..start();
        await resolver.resolve(word, household);
        resolve.add(watch.elapsedMicroseconds);
        if (word == words.first) {
          // ignore: avoid_print
          print('PERF scale smart $label resolve "$word": '
              '${queries.statements.length} statements, '
              '${queries.rowsRead} rows\n${queries.slowest(5)}');
        }
        watch.reset();
        await suggestions.suggest(word, household,
            suggestionContext: GrocerySuggestionContext.shoppingList, limit: 8);
        suggest.add(watch.elapsedMicroseconds);
        // Each keystroke of the word's first word, as typed.
        final first = word.split(' ').first;
        for (var n = 1; n <= first.length && n <= 4; n++) {
          watch.reset();
          await suggestions.suggest(first.substring(0, n), household,
              suggestionContext: GrocerySuggestionContext.shoppingList,
              limit: 8);
          typing.add(watch.elapsedMicroseconds);
        }
      }
      if (label == 'warm-up') continue;
      // ignore: avoid_print
      print('PERF scale smart $label (${words.length} words): '
          'resolve ${_stats(resolve)}; suggest ${_stats(suggest)}; '
          'keystroke ${_stats(typing)}; sql ${queries.statements.length} '
          'statements, ${queries.rowsRead} rows\n${queries.slowest(6)}');
    }

    // The offers of a household that has corrected 500 words: once after a
    // purchase, then on every line added.
    final learning = LearningService(db);
    final items = (await db.getHouseholdCanonicalIds(H.groupId)).toList();
    for (var i = 0; i < 500; i++) {
      await learning.wordMeans(
          groupId: H.groupId,
          userId: '',
          word: 'word $i',
          canonicalItemId: items[i % items.length]);
    }
    final cold = <int>[], warm = <int>[], taught = <int>[];
    for (var i = 0; i < 30; i++) {
      final restock = RestockService(db, prior: prior, learning: learning);
      final watch = Stopwatch()..start();
      await restock.next(
          groupId: H.groupId, listContextIds: items.take(12).toList());
      cold.add(watch.elapsedMicroseconds);
      watch.reset();
      await restock.next(
          groupId: H.groupId, listContextIds: items.take(12).toList());
      warm.add(watch.elapsedMicroseconds);
      watch.reset();
      await resolver.resolve('word $i', H.groupId);
      taught.add(watch.elapsedMicroseconds);
    }
    // ignore: avoid_print
    print('PERF scale smart restock: first ${_stats(cold)}; '
        'then ${_stats(warm)}; a taught word ${_stats(taught)}');
  }, timeout: const Timeout(Duration(minutes: 10)));
}
