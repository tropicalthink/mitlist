import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/widgets/icons.dart';

/// A name nobody drew shows an empty space and says nothing, so a slip in
/// one is only seen by whoever looks at that very row.
void main() {
  test('every icon named in the app is drawn', () {
    final named = RegExp(
        r"""(?:AppIcon\(\s*(?:name:\s*)?|\bicon:\s*|\biconName:\s*)'([A-Za-z0-9]+)'""");
    final missing = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      for (final m in named.allMatches(f.readAsStringSync())) {
        if (AppIcons.resolve(m[1]!) == null) missing.add('${f.path}: ${m[1]}');
      }
    }
    expect(missing, isEmpty);
  });
}
