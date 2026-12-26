import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter_test/flutter_test.dart';

import '../../tool/finish_web_build.dart';

/// The step between `flutter build web` and the web image: every file that
/// changes with the app gets an address of its own, and index.html names it.
void main() {
  late Directory web;

  void put(String path, String text) => File('${web.path}/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  String page() => File('${web.path}/index.html').readAsStringSync();

  /// The files the page names, by where they are.
  Iterable<String> named(String html) => [
        for (final m in RegExp(r'href="/([^"]+)"').allMatches(html)) m[1]!,
        for (final file
            in jsonDecode(RegExp(r'files = (\[[^\]]*\])').firstMatch(html)![1]!)
                as List)
          (file as String).substring(1),
      ];

  void build(
      {String part = 'part one',
      String app = 'app',
      String worker = 'database',
      String webApp = '',
      bool fresh = true}) {
    if (fresh && web.existsSync()) web.deleteSync(recursive: true);
    web.createSync();
    File('web/index.html').copySync('${web.path}/index.html');
    for (final name in [
      'invite_page.js',
      'first_list.js',
      'engine.js',
      'service_worker.js',
      'notification_copy.js',
      'offline_worker.js',
      'offline_worker_off.js',
      'manifest.json',
      'favicon.png',
      'favicon-32.png',
      'icons/Icon-192.png',
      'icons/badge-96.png',
    ]) {
      File('${web.path}/$name').createSync(recursive: true);
      File('web/$name').copySync('${web.path}/$name');
    }
    put('sqlite3.wasm', 'sqlite');
    put('drift_worker.dart.js', worker);
    put('scan_worker.dart.js', 'scanner');
    put('first_list_words.dart.js', 'words');
    put('scan/ort.wasm.min.js', 'runtime');
    put('assets/assets/models/scan/recognizer.onnx', 'model');
    put('assets/NOTICES', 'licences');
    put(
        'main.dart.js',
        '$app;db("/sqlite3.wasm");x={deferredLibraryParts:{de:[],en:[0],es:[],fr:[],nl:[],lists:[0]},'
            'deferredPartUris:["main.dart.js_1.part.js"]}');
    put('main.dart.js_1.part.js', part);
    // Flutter copies an earlier build's parts out of its cache.
    put('main.dart.js_9.part.js', 'left over');
    put('flutter.js', '');
    put('flutter_bootstrap.js',
        '_flutter.buildConfig={"mainJsPath":"main.dart.js"};\n_flutter.loader.load();');
    put('canvaskit/canvaskit.js', 'ck');
    put('canvaskit/chromium/canvaskit.js', 'ck');
    put('canvaskit/skwasm.js', 'other');
    put('canvaskit/webparagraph/canvaskit.js', 'other');
    put('assets/assets/fonts/InterVariable.ttf', 'the whole font');
    put(
        'assets/FontManifest.json',
        jsonEncode([
          {
            'family': 'Inter',
            'fonts': [
              {'asset': 'assets/fonts/InterVariable.ttf'},
            ],
          },
        ]));
    put('fonts/InterVariable.ttf', 'the cut');
    finishWebBuild(web, apiBase: 'https://api.example.org', webApp: webApp);
  }

  setUp(() => web = Directory.systemTemp.createTempSync('finish_web'));
  tearDown(() => web.deleteSync(recursive: true));

  test('a pasted link shows its picture: by its whole address where known', () {
    build();
    expect(page(),
        contains('<meta property="og:image" content="/icons/link-card.png">'));
    expect(page(), isNot(contains('og:url')));
    build(webApp: 'https://app.example.org/');
    expect(
        page(),
        contains(
            '<meta property="og:url" content="https://app.example.org/">'));
    expect(
        page(),
        contains('<meta property="og:image" '
            'content="https://app.example.org/icons/link-card.png">'));
  });

  test('an open tab of a build before the hashes still gets its files', () {
    build();
    expect(
        File('${web.path}/assets/assets/fonts/InterVariable.ttf')
            .readAsStringSync(),
        'the cut');
    expect(File('${web.path}/canvaskit/chromium/canvaskit.js').existsSync(),
        isTrue);
  });

  test('everything the page names is there', () {
    build();
    final html = page();
    expect(
        named(html).where((f) => f.startsWith(RegExp('js|a/'))), hasLength(3));
    for (final file in named(html).where((f) => f.contains('/'))) {
      expect(File('${web.path}/$file').existsSync(), isTrue, reason: file);
    }
    final app = RegExp(r'"mainJsPath":"([^"]+)"').firstMatch(html)![1]!;
    final code = File('${web.path}/$app').readAsStringSync();
    final part = RegExp(r'Uris:\["(.+)"\]').firstMatch(code)![1]!;
    expect(File('${web.path}/js/$part').readAsStringSync(), 'part one');
    // The page asks for the list's part itself.
    expect(html, contains('"lists":["$part"]'));
    for (final base in ['assetBase', 'canvasKitBaseUrl']) {
      final dir = RegExp('$base: "/([^"]+)/"').firstMatch(html)![1]!;
      expect(Directory('${web.path}/$dir').existsSync(), isTrue);
    }
    expect(html, contains('content="https://api.example.org"'));
    // Loader and invite page are in it.
    expect(html, isNot(contains('src="')));
    expect(html, contains('mitlistInvite'));
    expect(File('${web.path}/flutter_bootstrap.js').existsSync(), isFalse);
    // The first list's page is in it too, with the build's own faces and
    // reader of lines.
    expect(html, contains('mitlistFirstList'));
    final faces = RegExp(r"'/(a/[^']+\.ttf)'").allMatches(html);
    expect(faces, hasLength(3));
    expect(File('${web.path}/${faces.first[1]}').readAsStringSync(), 'the cut');
    final words = RegExp(r"READER = '/([^']+)'").firstMatch(html)![1]!;
    expect(File('${web.path}/$words').readAsStringSync(), 'words');
    for (final gone in ['first_list.js', 'first_list_words.dart.js']) {
      expect(File('${web.path}/$gone').existsSync(), isFalse);
    }
    expect(
        web.listSync(recursive: true).whereType<File>().where((f) =>
            f.path.contains('part.js') ||
            utf8.decode(f.readAsBytesSync(), allowMalformed: true) ==
                'left over'),
        isEmpty);
  });

  test('the page\'s own questions go before the 1.5 MB the app is made of', () {
    build();
    final html = page();
    // A preload in the page itself is asked for before any script has run,
    // and on a slow line the answers then come behind it: the first list came
    // after 10 s instead of 1.
    expect(html, isNot(contains('rel="preload"')));
    // They are let go once the questions are answered, or after a second.
    expect(
        html,
        matches(RegExp(r'\[early\.providers, early\.signedOut\][\s\S]{0,80}'
            r'mitlistFiles\(\)')));
    expect(html, contains('else setTimeout(mitlistFiles, 1000);'));
    // Someone signed in waits for nothing.
    expect(html, contains('if (signedIn) mitlistFiles();'));
  });

  /// What the page's build says a device keeps: size and hash by address.
  Map<String, List<Object?>> saved() {
    final build = RegExp('name="mitlist-build" content="([^"]+)"')
        .firstMatch(page())![1]!;
    final list =
        jsonDecode(File('${web.path}/js/files.$build.json').readAsStringSync())
            as Map;
    expect(list['build'], build);
    return {
      for (final file in (list['files'] as List).cast<List<Object?>>())
        file[0]! as String: file.sublist(1),
    };
  }

  test('the build lists every file the app needs without a connection', () {
    build();
    final files = saved();
    for (final MapEntry(key: path, value: [size, hash]) in files.entries) {
      final bytes = File('${web.path}$path').readAsBytesSync();
      expect(size, bytes.length, reason: path);
      expect(hash, 'sha256-${base64.encode(sha256.convert(bytes).bytes)}',
          reason: path);
    }
    // The first list's page never opens offline: the app does.
    expect(files.keys.where((path) => path.contains('words')), isEmpty);
    // All the page names, the app, its parts, the database and its worker.
    for (final file in named(page()).where((f) => f.contains('/'))) {
      expect(files, contains('/$file'));
    }
    for (final dir in ['js', 'ck']) {
      for (final f in Directory('${web.path}/$dir')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => !RegExp(r'js/(files|words)\.').hasMatch(f.path))) {
        expect(files, contains(f.path.substring(web.path.length)));
      }
    }
    expect(files.keys, contains(matches(r'^/js/sqlite3\..*\.wasm$')));
    expect(
        files,
        allOf(
            contains('/drift_worker.dart.js'),
            contains('/manifest.json'),
            contains('/favicon.png'),
            contains('/favicon-32.png'),
            contains('/icons/Icon-192.png'),
            contains('/icons/badge-96.png')));
    expect(files.keys.where((f) => f.contains('NOTICES')), isEmpty);
    // Of the scanner only its worker: that keeps its models and its runtime
    // itself, once someone has scanned.
    expect(
        files.keys.where((f) => f.contains('scan')), ['/scan_worker.dart.js']);
  });

  test('any change makes another build, also in a file that keeps its address',
      () {
    String build_() => RegExp('name="mitlist-build" content="([^"]+)"')
        .firstMatch(page())![1]!;
    build();
    final before = build_();
    build();
    expect(build_(), before);
    build(worker: 'another database');
    expect(build_(), isNot(before));
  });

  test('one worker for notifications and offline, and the way out of it', () {
    build();
    final on = File('${web.path}/service_worker.js').readAsStringSync();
    final off = File('${web.path}/service_worker_off.js').readAsStringSync();
    for (final worker in [on, off]) {
      expect(worker, contains("addEventListener('push'"));
      expect(worker, contains("addEventListener('notificationclick'"));
      expect(worker, contains('self.notificationCatalog ='));
      expect(worker, isNot(contains('importScripts')));
    }
    // The one waits for the page that runs, the way out for nobody.
    expect(on, isNot(contains("addEventListener('install'")));
    expect(on, contains('if (mitlistTakeOver) self.skipWaiting()'));
    expect(off, contains("addEventListener('install', () => self.skipWaiting"));
    expect(on, contains("addEventListener('fetch'"));
    expect(off, isNot(contains("addEventListener('fetch'")));
    expect(off, contains('caches.delete'));
    // Once a visit again, for what one time missed.
    expect(off, contains('event.data.mitlistSave) drop(event)'));
    // The name the one keeps under is one the other throws away.
    final store = RegExp("STORE = '([^']+)'").firstMatch(on)![1]!;
    final gone = RegExp("startsWith\\('([^']+)'\\)").allMatches(off).last[1]!;
    expect(store, startsWith(gone));
    expect(File('${web.path}/offline_worker.js').existsSync(), isFalse);
  });

  test('a second build into the same folder is finished like the first', () {
    build();
    final first = page();
    build(fresh: false);
    expect(page(), first);
  });

  test('the app\'s own engine comes with it, and a page without it', () {
    build();
    final html = page();
    final engine = RegExp(r'script\.src = "/([^"]+)"').firstMatch(html)![1]!;
    expect(engine, startsWith('js/engine.'));
    expect(File('${web.path}/$engine').readAsStringSync(),
        File('web/engine.js').readAsStringSync());
    expect(saved(), contains('/$engine'));
    expect(File('${web.path}/engine.js').existsSync(), isFalse);
    // For MITLIST_WEB_ENGINE=canvaskit: the same page but for one line.
    const line = '\n  <meta name="mitlist-engine" content="canvaskit">';
    final other = File('${web.path}/index_canvaskit.html').readAsStringSync();
    expect(html, isNot(contains(line)));
    expect(other.replaceFirst(line, ''), html);
    // The page looks for that line before it fetches anything to draw with.
    expect(other.indexOf(line), lessThan(other.indexOf('function draws()')));
  });

  test('a change gives new addresses, up to the page', () {
    build();
    final before = page();
    build();
    expect(page(), before);
    // A change in one part has to reach someone holding the old app file.
    build(part: 'part two');
    final after = page();
    String app(String html) =>
        RegExp(r'"mainJsPath":"([^"]+)"').firstMatch(html)![1]!;
    String build_(String html) =>
        RegExp('name="mitlist-build" content="([^"]+)"').firstMatch(html)![1]!;
    expect(app(after), isNot(app(before)));
    expect(build_(after), isNot(build_(before)));
    // The fonts did not change: nobody downloads them again.
    expect(named(after).where((f) => f.startsWith('a/')),
        named(before).where((f) => f.startsWith('a/')));
  });

  test('the web gets its own fonts and never asks Google for Roboto', () {
    build();
    final font = named(page()).firstWhere((f) => f.endsWith('.ttf'));
    expect(File('${web.path}/$font').readAsStringSync(), 'the cut');
    final manifest = named(page()).firstWhere((f) => f.endsWith('.json'));
    expect(File('${web.path}/$manifest').readAsStringSync(),
        contains('"family":"Roboto"'));
  });

  test('a folder moves to another disk too, as Docker builds need', () {
    final shm = Directory('/dev/shm').createTempSync('move');
    addTearDown(() => shm.deleteSync(recursive: true));
    final from = Directory('${shm.path}/assets')..createSync();
    File('${from.path}/deep/er/a.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync('a');
    File('${from.path}/b.txt').writeAsStringSync('b');
    web.createSync();
    expect(() => from.renameSync('${web.path}/renamed'),
        throwsA(isA<FileSystemException>()),
        reason: 'the same disk proves nothing');

    moveFolder(from, '${web.path}/moved');
    expect(from.existsSync(), isFalse);
    expect(File('${web.path}/moved/deep/er/a.txt').readAsStringSync(), 'a');
    expect(File('${web.path}/moved/b.txt').readAsStringSync(), 'b');
  }, skip: Directory('/dev/shm').existsSync() ? null : 'needs a second disk');

  test('renderers the build does not use stay behind', () {
    build();
    final files = [
      for (final f in web.listSync(recursive: true)) f.path,
    ].join('\n');
    expect(files, isNot(contains('skwasm')));
    expect(files, isNot(contains('webparagraph')));
    expect(files, contains('chromium/canvaskit.js'));
  });

  test('a build it does not understand is refused', () {
    put('main.dart.js', 'app;"main.dart.js_1.part.js"');
    put('assets/FontManifest.json', '[{"family":"Inter","fonts":[]}]');
    put('canvaskit/canvaskit.js', '');
    expect(() => finishWebBuild(web), throwsStateError);
  });
}
