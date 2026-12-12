import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Flutter web names its files without a content hash
/// (`assets/assets/grocery/seed.json`, `assets/fonts/MaterialIcons-Regular.otf`,
/// `main.dart.js`), so a copy a browser keeps for a year outlives the update
/// that changed it. The web image's nginx must have browsers check back.
void main() {
  final conf = File('nginx/default.conf.template').readAsStringSync();
  final blocks = {
    for (final m
        in RegExp(r'location\s+([^{]+?)\s*\{([^}]*)\}').allMatches(conf))
      m[1]!: m[2]!,
  };

  test('nothing the web app serves is cached as immutable', () {
    expect(conf, isNot(contains('immutable')));
  });

  test('assets and the app\'s own files are checked again on every load', () {
    for (final location in ['/assets/', '/']) {
      expect(blocks[location], contains('Cache-Control "no-cache"'),
          reason: 'location $location');
    }
  });
}
