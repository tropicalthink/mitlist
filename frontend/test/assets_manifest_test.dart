import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// pubspec.yaml lists assets/grocery/ file by file (some are for one
/// platform only), so a new file dropped there would silently not ship.
/// What tool/build_web_seed.dart and intelligence/ml/build_grocery_db.py read;
/// the app ships what they write.
const _sources = {
  'assets/grocery/seed.json',
  'assets/grocery/seed.version.json',
  'assets/grocery/off_aliases.json',
};

void main() {
  test('every grocery asset is listed in pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final files = Directory('assets/grocery')
        .listSync()
        .whereType<File>()
        .map((f) => 'assets/grocery/${f.uri.pathSegments.last}')
        .where((path) => !path.endsWith('/.gitkeep'))
        .where((path) => !_sources.contains(path));
    for (final path in files) {
      expect(pubspec, contains(path), reason: '$path is not in pubspec.yaml');
    }
  });
}
