import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The bottom-bar tabs are branch roots of one StatefulShellRoute. Pushing one
/// (`pushNamed('money')`) stacks a second copy of the shell over the first:
/// in debug builds go_router asserts on the duplicate page key, and the tab
/// bar, back button and branch state stop matching. Going to a tab switches
/// branch instead, which is what a person expects from "Add expense" or an
/// activity row.
const _tabRoots = ['home', 'chores', 'recipes', 'money', 'lists'];

void main() {
  test('no screen pushes a tab root; it goes to it', () {
    final pattern = RegExp(
        "pushNamed\\(\\s*'(${_tabRoots.join('|')})'\\s*[,)]");
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (pattern.hasMatch(lines[i])) {
          offenders.add('${entity.path}:${i + 1}: ${lines[i].trim()}');
        }
      }
    }
    expect(offenders, isEmpty);
  });
}
