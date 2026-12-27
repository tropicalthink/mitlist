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
      '/icons/badge-96.png',
      '/favicon.png',
      '/favicon-32.png',
    ]) {
      expect(kept.hasMatch('200$path'), isFalse, reason: path);
    }
  });

  test('the page and the app\'s own files are checked again on every load', () {
    expect(blocks[r'~ ^/index(_canvaskit)?\.html$'], contains('no-store'));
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

  test(
      'every file says its type is final, who may frame it and what a link '
      'out tells', () {
    final server = conf.substring(conf.indexOf('server {'));
    final own = server.substring(0, server.indexOf('location'));
    expect(own, contains('add_header X-Content-Type-Options "nosniff" always'));
    expect(
        own,
        contains('add_header Content-Security-Policy '
            r'"frame-ancestors ${MITLIST_FRAME_ANCESTORS}" always'));
    expect(own, contains('add_header Referrer-Policy'));
    // A block with a header of its own would otherwise drop these.
    expect(own, contains('add_header_inherit merge;'));
    for (final file in ['Dockerfile.prod', '../selfhost/Dockerfile']) {
      final image = File(file).readAsStringSync();
      expect(image, contains('''MITLIST_FRAME_ANCESTORS="'self'"'''),
          reason: '$file: without a value nginx would not start');
      expect(image, contains('MITLIST_HSTS=""'), reason: file);
    }
  });

  test('the web server can put everyone back on Flutter\'s own engine', () {
    expect(conf, contains(r'rewrite ^/index\.html$ $mitlist_page;'));
    expect(conf, contains('/index_canvaskit.html;'));
    // An invite's link gives the page without going through the address above.
    expect(conf, contains(r'try_files $mitlist_page =404;'));
    for (final file in ['Dockerfile.prod', '../selfhost/Dockerfile']) {
      expect(File(file).readAsStringSync(), contains('MITLIST_WEB_ENGINE=own'),
          reason: file);
    }
  });

  test('keeping to https is said only over https, and only where asked', () {
    final hsts = conf.substring(
        conf.indexOf(r'map $mitlist_forwarded_proto $mitlist_hsts {'),
        conf.indexOf('# Which files a browser may keep'));
    expect(hsts, contains('default ""'));
    expect(hsts, contains(r'https   "${MITLIST_HSTS}"'));
  });

  test('a page from before the hashes loads again instead of staying blank',
      () {
    expect(blocks[r'~ ^/(flutter_bootstrap|main\.dart)\.js$'],
        contains('location.reload()'));
  });
}
