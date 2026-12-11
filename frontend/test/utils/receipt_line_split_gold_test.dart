import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/line_split.dart';

/// How often a receipt line starts out split between the right people, on
/// made-up households read receipt by receipt (test/fixtures/
/// receipt_line_split_gold.json). Each receipt's true split is remembered
/// afterwards, as saving a split by item does. "Confident wrong" is a line
/// given to some people only when that is not who it was for; the floors
/// only go up.
void main() {
  test('receipt lines start out split between the right people', () {
    final gold = jsonDecode(File('test/fixtures/receipt_line_split_gold.json')
        .readAsStringSync()) as Map<String, dynamic>;
    var lines = 0, right = 0, baselineRight = 0, confidentWrong = 0;
    final misses = <String>[];
    for (final household in gold['households'] as List) {
      final members = [
        for (final m in household['members'] as List) m as String
      ];
      final addedBy = {
        for (final e in (household['listAdds'] as Map).entries)
          e.key as String: {
            for (final c in (e.value as Map).entries)
              c.key as String: c.value as int,
          },
      };
      final chosen = <String, Set<String>>{};
      for (final receipt in household['receipts'] as List) {
        final evidence = LineEvidence(addedBy: addedBy, chosen: Map.of(chosen));
        for (final line in receipt as List) {
          final truth = {for (final p in line['people'] as List) p as String};
          final keys = [
            if (line['key'] != null) line['key'] as String,
            lineKey(line['name'] as String),
          ];
          final guess = defaultLinePeople(
              keys: keys, members: members, evidence: evidence);
          lines++;
          if (truth.length == members.length) baselineRight++;
          if (guess.length == truth.length && guess.containsAll(truth)) {
            right++;
          } else {
            if (guess.length < members.length) confidentWrong++;
            misses.add('${household['name']}: ${line['name']} -> $guess, '
                'want $truth');
          }
        }
        for (final line in receipt) {
          final truth = {for (final p in line['people'] as List) p as String};
          if (line['key'] != null) chosen[line['key'] as String] = truth;
          chosen[lineKey(line['name'] as String)] = truth;
        }
      }
    }
    String pct(int n) => '${(n * 100 / lines).toStringAsFixed(1)}%';
    // ignore: avoid_print
    print('receipt line split gold: $right/$lines right (${pct(right)}), '
        'everyone-equally $baselineRight/$lines (${pct(baselineRight)}), '
        '$confidentWrong confident wrong\n${misses.join('\n')}');
    expect(right / lines, greaterThanOrEqualTo(0.85));
    expect(confidentWrong, lessThanOrEqualTo(3));
  });
}
