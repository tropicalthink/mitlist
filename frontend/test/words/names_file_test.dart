import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/words/word_names.dart';

void main() {
  test('a browser reads the names a phone has', () {
    expect(File('web/word_names.txt').readAsStringSync(), kWordNames,
        reason: 'both are written by intelligence/words/build.sh --names');
  });
}
