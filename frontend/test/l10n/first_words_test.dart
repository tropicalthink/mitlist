import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/gen_first_words.dart';

/// The first list's words are copies of the app's (tool/gen_first_words.dart),
/// so a browser need not wait for all of them. A changed text has to be
/// copied again.
void main() {
  // dart format wraps the lines its own way.
  String bare(String code) =>
      code.replaceAll(RegExp(r'\s+'), '').replaceAll(',)', ')');

  test('the first list says what the app says', () {
    firstWords().forEach((name, text) {
      expect(
        bare(File('lib/l10n/first/$name').readAsStringSync()),
        bare(text),
        reason: 'run: dart run tool/gen_first_words.dart '
            '&& dart format lib/l10n/first',
      );
    });
  });
}
