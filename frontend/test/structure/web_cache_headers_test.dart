import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A copy a browser keeps for a year outlives the update that changed it, so
/// only files with the hash of their content in the address may be kept
/// (tool/finish_web_build.dart); all others are checked again on every load.
void main() {
  final conf = File('nginx/default.conf.template').readAsStringSync();
  final blocks = {
    for (final m
        in RegExp(r'location\s+([^{]+?)\s*\{([^}]*(?:\{\s*\}[^}]*)*)\}')
            .allMatches(conf))
      m[1]!: m[2]!,
  };
  final kept =
      RegExp(RegExp(r'"~(\S+)"\s+"[^"]*immutable"').firstMatch(conf)![1]!);

  test('only the hashed addresses are kept for good', () {
    expect('immutable'.allMatches(conf), hasLength(1));
    for (final path in [
      '/js/main.0123456789ab.js',
      '/js/12.0123456789ab.js.br',
      '/a/0123456789ab/assets/FontManifest.json',
      '/ck/0123456789ab/chromium/canvaskit.wasm',
    ]) {
      expect(kept.hasMatch('200$path'), isTrue, reason: path);
    }
    for (final path in [
      '/',
      '/index.html',
      '/join/ck',
      '/assets/assets/words/model.bin',
      '/sqlite3.wasm',
      '/drift_worker.dart.js',
      '/service_worker.js',
      '/manifest.json',
      '/icons/Icon-192.png',
    ]) {
      expect(kept.hasMatch('200$path'), isFalse, reason: path);
    }
  });

  test('the page and the app\'s own files are checked again on every load', () {
    expect(blocks['= /index.html'], contains('no-store'));
    expect(blocks['/'], contains('Cache-Control "no-cache"'));
  });

  test('a file that is gone is a 404 nobody keeps, never the app\'s page', () {
    final hashed = blocks['~ ^/(js|a|ck|assets|canvaskit)/']!;
    expect(hashed, contains('=404'));
    expect(hashed, contains(r'$mitlist_cache always'));
    final gone = RegExp(r'"~\^404"\s+"no-store"').firstMatch(conf)!;
    final forGood = RegExp(r'immutable"').firstMatch(conf)!;
    expect(gone.start, lessThan(forGood.start), reason: 'first match wins');
    expect(kept.hasMatch('404/js/main.0123456789ab.js'), isFalse);
  });

  test('a page from before the hashes loads again instead of staying blank',
      () {
    expect(blocks[r'~ ^/(flutter_bootstrap|main\.dart)\.js$'],
        contains('location.reload()'));
  });
}
