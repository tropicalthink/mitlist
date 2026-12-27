// Turns `flutter build web` output into what the web image serves:
//
//   flutter build web --release --pwa-strategy none --no-web-resources-cdn …
//   dart run tool/finish_web_build.dart [--api-base=https://api…]
//       [--web-app=https://app…] build/web
//
// * Files that change with the app get the hash of their content in their
//   address: js/ (the app, its parts and what draws it), a/<hash>/ (assets),
//   ck/<hash>/ (CanvasKit). A browser keeps those for good, and index.html,
//   which it asks for every time, names the ones to use: the second visit
//   downloads nothing, and an update reaches everyone on their next one
//   (nginx/default.conf.template serves them so). The addresses from before
//   that, assets/ and canvaskit/, lead to the same files.
// * index_canvaskit.html is the same page, drawn by CanvasKit instead of the
//   app's own engine (web_engine/README.md): the way back to that one
//   (docs/release-runbook.md).
// * index.html holds the loader and the invite page itself and names the
//   fonts, so nothing waits for a file that only names the next one.
// * The fonts are the web's own cuts (tool/subset_web_fonts.py).
// * js/files.<build>.json lists the build's files with their size and hash,
//   and service_worker.js gets web/offline_worker.js: together they open the
//   app without a connection. service_worker_off.js is the way out of that
//   (docs/release-runbook.md).
//
// The build works without this step too, as `flutter run` does.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;

void main(List<String> args) {
  String option(String name) => args
      .where((a) => a.startsWith('--$name='))
      .map((a) => a.substring(name.length + 3))
      .fold('', (_, value) => value);
  final paths = args.where((a) => !a.startsWith('--')).toList();
  if (paths.length != 1) {
    stderr.writeln('Usage: finish_web_build.dart [--api-base=URL] '
        '[--web-app=URL] <build/web>');
    exitCode = 64;
    return;
  }
  finishWebBuild(
    Directory(paths.single),
    apiBase: option('api-base'),
    webApp: option('web-app'),
  );
}

/// Moves [from] to [to], also where the system cannot rename it: in a Docker
/// build, a folder an earlier step made (EXDEV on many hosts).
void moveFolder(Directory from, String to) {
  const crossDevice = 18;
  try {
    from.renameSync(to);
    return;
  } on FileSystemException catch (e) {
    if (e.osError?.errorCode != crossDevice) rethrow;
  }
  Directory(to).createSync();
  for (final e in from.listSync(recursive: true)) {
    final target = '$to${e.path.substring(from.path.length)}';
    if (e is Directory) {
      Directory(target).createSync(recursive: true);
    } else if (e is File) {
      File(target).parent.createSync(recursive: true);
      e.copySync(target);
    }
  }
  from.deleteSync(recursive: true);
}

void finishWebBuild(Directory web, {String apiBase = '', String webApp = ''}) {
  final root = web.path;
  File at(String path) => File('$root/$path');

  // What finishing an earlier build here left behind. Flutter wrote this one
  // through its links, into the folders they lead to.
  for (final name in ['assets', 'canvaskit']) {
    final link = Link('$root/$name');
    if (!link.existsSync()) continue;
    final files = Directory(link.resolveSymbolicLinksSync());
    link.deleteSync();
    moveFolder(files, '$root/$name');
  }
  for (final name in ['js', 'a', 'ck']) {
    final dir = Directory('$root/$name');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }

  // Renderers this build does not use.
  for (final e in Directory('$root/canvaskit').listSync()) {
    final name = e.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
    if (RegExp('^(skwasm|wimp|webparagraph)').hasMatch(name) ||
        name.endsWith('.symbols')) {
      e.deleteSync(recursive: true);
    }
  }

  _useWebFonts(web);

  // The parts first: the app names them.
  Directory('$root/js').createSync();
  var main = at('main.dart.js').readAsStringSync();
  final parts = <String, String>{};
  for (final part in web
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.part.js'))) {
    final name = part.uri.pathSegments.last;
    // Flutter copies an earlier build's parts out of its cache.
    if (main.contains('"$name"')) parts[name] = part.readAsStringSync();
    part.deleteSync();
  }
  // The database's own engine goes by its content too. Tabs of an earlier
  // build ask for it at the old address.
  final sqlite = 'js/sqlite3.${_hash([at('sqlite3.wasm')])}.wasm';
  at('sqlite3.wasm').copySync('$root/$sqlite');
  final database = [
    for (final MapEntry(key: name, value: code) in parts.entries)
      if (code.contains('"/sqlite3.wasm"')) name,
  ].singleOrNull;
  if (database == null) {
    throw StateError('expected one part to name "/sqlite3.wasm"');
  }
  parts[database] =
      _replaceOnce(parts[database]!, '"/sqlite3.wasm"', '"/$sqlite"');
  // What there is to buy, which the app and the scanner's worker read
  // (lib/services/words/known_words_web.dart).
  final words = 'known_words.${_hash([at('known_words.txt')])}.txt';
  at('known_words.txt').renameSync('$root/js/$words');
  String named(String code) =>
      _replaceOnce(code, '"/known_words.txt"', '"/js/$words"');
  main = named(main);
  // A first visit starts with small cuts of the fonts (_askForFiles).
  main = _replaceOnce(main, '"FontManifest.json"',
      '(self.mitlistFonts?mitlistFonts.first:"FontManifest.json")');
  final scanner = at('scan_worker.dart.js');
  scanner.writeAsStringSync(named(scanner.readAsStringSync()));
  main = _joinParts(main, parts, (name, code) {
    final hashed = '$name.${_text(code)}.js';
    at('js/$hashed').writeAsStringSync(code);
    return hashed;
  });
  // Which of Google's 500 faces has which letter: 80 KB of the app that only
  // CanvasKit looks up. What draws the app leaves letters our fonts lack to the
  // device, so only a browser that draws with CanvasKit fetches them.
  final (without, faces) = _withoutGooglesFaces(main);
  main = without;
  final faceTables = 'js/faces.${_text(faces)}.js';
  at(faceTables).writeAsStringSync(faces);
  at('main.dart.js').writeAsStringSync(main);
  // What draws the app (web_engine/README.md).
  final engine = 'js/engine.${_hash([at('engine.js')])}.js';
  at('engine.js').renameSync('$root/$engine');
  final early = _partsFor(main, [
    for (final language in _languages) ...[language, 'words_$language'],
    'rest',
    'lists',
  ]);
  early['rest']!.add(words);
  final mainJs = 'js/main.${_hash([at('main.dart.js')])}.js';
  at('main.dart.js').renameSync('$root/$mainJs');

  String moved(String from, String under, {required bool keepName}) {
    final dir = Directory('$root/$from');
    final files = dir.listSync(recursive: true).whereType<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    final base = '$under/${_hash(files, relativeTo: dir.path)}';
    Directory('$root/$under').createSync();
    if (keepName) Directory('$root/$base').createSync();
    moveFolder(dir, keepName ? '$root/$base/$from' : '$root/$base');
    return base;
  }

  // Flutter adds "assets/" to the base itself.
  final assets = moved('assets', 'a', keepName: true);
  final canvasKit = moved('canvaskit', 'ck', keepName: false);
  // Tabs of a build from before the hashes are still open when this one goes
  // out, and ask for their fonts, shaders and data at the old addresses.
  Link('$root/assets').createSync('$assets/assets');
  Link('$root/canvaskit').createSync(canvasKit);

  var bootstrap = at('flutter_bootstrap.js').readAsStringSync();
  bootstrap = _replaceOnce(
      bootstrap, '"mainJsPath":"main.dart.js"', '"mainJsPath":"$mainJs"');
  // The app's code has the line to itself, but for the little engine that draws
  // it. CanvasKit, where a browser needs that, comes while the code starts: side
  // by side both arrive late, and a phone's processor then begins with nothing
  // left to download. In the browser's cache the code has come at once.
  bootstrap = _replaceOnce(
    bootstrap,
    '_flutter.loader.load();',
    '(function () {\n'
        'var started = false;\n'
        'function start() { mitlistEngine.then(run); }\n'
        'function run() {\n'
        'if (started) return;\n'
        'started = true;\n'
        'var config = {assetBase: "/$assets/", canvasKitBaseUrl: "/$canvasKit/"};\n'
        // Its canvases are the page's own, drawn on directly.
        'if (window.flutterCanvasKit) config.canvasKitForceCpuOnly = '
        'config.canvasKitForceMultiSurfaceRasterizer = true;\n'
        '_flutter.loader.load({config: config});\n'
        '}\n'
        'mitlistFiles.asked.then(function () {\n'
        'var code = document.getElementById("app-code");\n'
        'if (!code.relList.supports("preload") || '
        'performance.getEntriesByName(code.href).length) return start();\n'
        'code.came = start;\n'
        '});\n'
        '})();',
  ).replaceAll(RegExp(r'^//# sourceMappingURL=.*$', multiLine: true), '');

  List<String> fontsOf(String manifest) => {
        manifest,
        for (final family
            in (jsonDecode(at('$assets/assets/$manifest').readAsStringSync())
                    as List)
                .cast<Map<String, dynamic>>())
          for (final font
              in (family['fonts'] as List).cast<Map<String, dynamic>>())
            font['asset'] as String,
      }.map((font) => '/$assets/assets/${Uri.encodeFull(font)}').toList();
  final fonts = fontsOf('FontManifest.json');
  early['fonts'] = fonts;

  var html = at('index.html').readAsStringSync();
  // The page has the comments a reader of the source needs; a visitor's
  // phone does not.
  html = html.replaceAll(RegExp(r'\s*<!--[\s\S]*?-->'), '');
  html = _replaceOnce(
    html,
    '<meta name="mitlist-api" content="">',
    '<meta name="mitlist-api" content="${_attribute(apiBase)}">\n'
        '  <meta name="mitlist-build" content="">',
  );
  // A chat shows the picture of a pasted link only from its whole address,
  // which a build knows only when it is told where it will be served.
  final home = webApp.replaceFirst(RegExp(r'/+$'), '');
  if (home.isNotEmpty) {
    html = _replaceOnce(
      html,
      '<meta property="og:image" content="/icons/link-card.png">',
      '<meta property="og:url" content="${_attribute('$home/')}">\n'
          '  <meta property="og:image" '
          'content="${_attribute('$home/icons/link-card.png')}">',
    );
  }
  html = _replaceOnce(
    html,
    '<link rel="manifest"',
    '<script>${_inline(_askForFiles('/$mainJs', '/$engine', '/$faceTables', fonts, fontsOf('$_firstFonts.json')))}</script>\n  <link rel="manifest"',
  );
  final invitePage = _replaceOnce(at('invite_page.js').readAsStringSync(),
      'var PARTS = {};', 'var PARTS = ${jsonEncode(early)};');
  html = _replaceOnce(html, '<script src="invite_page.js"></script>',
      '<script>${_inline(invitePage)}</script>');
  var firstList = at('first_list.js').readAsStringSync();
  if (!firstList.contains("'fonts/first/")) {
    throw StateError('first_list.js names no fonts');
  }
  firstList = firstList.replaceAll(
      "'fonts/first/", "'/$assets/assets/assets/fonts/first/");
  html = _replaceOnce(html, '<script src="first_list.js"></script>',
      '<script>${_inline(firstList)}</script>');
  html = _replaceOnce(
      html,
      '<script src="flutter_bootstrap.js" async></script>',
      '<script>${_inline(bootstrap)}</script>');

  // What the app needs to open and run without a connection. Its build is
  // everything in it, the page included: a page and files that do not belong
  // together have different ones.
  final files = _filesToSave(web);
  final build = _text(html + jsonEncode(files));
  at('js/files.$build.json')
      .writeAsStringSync(jsonEncode({'build': build, 'files': files}));
  for (final (name, engine) in [
    ('index.html', ''),
    // The web server gives this one in its place (MITLIST_WEB_ENGINE).
    (
      'index_canvaskit.html',
      '\n  <meta name="mitlist-engine" content="canvaskit">'
    ),
  ]) {
    at(name).writeAsStringSync(_replaceOnce(
      html,
      '<meta name="mitlist-build" content="">',
      '<meta name="mitlist-build" content="$build">$engine',
    ));
  }

  // One file each, words included: a browser looks for a change in this file.
  final worker = _replaceOnce(
    at('service_worker.js').readAsStringSync(),
    "importScripts('notification_copy.js');",
    at('notification_copy.js').readAsStringSync(),
  );
  for (final (name, part) in [
    ('service_worker.js', at('offline_worker.js')),
    ('service_worker_off.js', at('offline_worker_off.js')),
  ]) {
    at(name).writeAsStringSync('$worker\n${part.readAsStringSync()}');
    part.deleteSync();
  }

  for (final gone in [
    'invite_page.js',
    'first_list.js',
    'flutter_bootstrap.js',
    'flutter.js',
  ]) {
    at(gone).deleteSync();
  }
}

/// [address, size, hash] of each file kept on a device that has opened the app
/// once. The licences (1.5 MB, one page about the app) stay with the server,
/// and so do the scanner's models and runtime (21 MB): its worker keeps those
/// itself from the first scan on.
List<List<Object>> _filesToSave(Directory web) {
  final files = [
    for (final dir in ['js', 'a', 'ck'])
      ...Directory('${web.path}/$dir').listSync(recursive: true),
    // These keep their address; see offline_worker.js.
    for (final name in [
      'drift_worker.dart.js',
      'scan_worker.dart.js',
      'manifest.json',
      'favicon.png',
      'favicon-32.png',
      'icons/Icon-192.png',
      'icons/badge-96.png',
    ])
      File('${web.path}/$name'),
  ].whereType<File>();
  return [
    for (final file in files)
      if (!file.path.endsWith('/NOTICES') &&
          !file.path.contains('/assets/models/scan/'))
        [
          Uri.encodeFull(file.path.substring(web.path.length)),
          file.lengthSync(),
          'sha256-${base64.encode(sha256.convert(file.readAsBytesSync()).bytes)}',
        ],
  ]..sort((a, b) => (a.first as String).compareTo(b.first as String));
}

const _languages = ['de', 'en', 'es', 'fr', 'nl'];

/// dart2js makes a file for every set of parts that use the same code: 250 of
/// them, most of a few KB, half of which are always asked for together. So
/// they are joined ([write] keeps a file and says its name), and the answer is
/// [main] with their new names:
///
/// * what the first words need in every language goes into the app itself;
/// * everything the rest of the app is made of (lib/first/rest.dart) is one
///   file, with the small things that a few areas share;
/// * the others stay as they are: an area's own code, a language's words.
String _joinParts(
  String main,
  Map<String, String> parts,
  String Function(String name, String code) write,
) {
  const small = 10 * 1024;
  final (libraries, files) = _partsIn(main);
  // The parts tell each other apart by a hash of 28 letters: a number does.
  final hashes = _partHashes.firstMatch(main);
  if (hashes != null) {
    final numbers = <String>[];
    for (final (i, hash) in (jsonDecode(hashes[1]!) as List).indexed) {
      numbers.add('${i + 1}');
      parts[files[i]] =
          _replaceOnce(parts[files[i]]!, '["$hash"]', '["${numbers.last}"]');
    }
    main = main.replaceFirst(
        _partHashes, 'deferredPartHashes:${jsonEncode(numbers)}');
  }
  final joined = <String, List<int>>{};
  for (final i in Iterable<int>.generate(files.length)) {
    final users = [
      for (final MapEntry(key: name, value: units) in libraries.entries)
        if (units.contains(i)) name,
    ];
    final code = parts[files[i]];
    if (code == null) throw StateError('${files[i]} is not there');
    final first = users.where(_languages.contains);
    final into = first.length > 1
        ? ''
        : first.isNotEmpty
            ? first.single
            : users.contains('rest') ||
                    users.length > 1 &&
                        (code.length < small ||
                            users.every((u) => u.startsWith('words_')))
                ? 'rest'
                : users.join('-');
    joined.putIfAbsent(into, () => []).add(i);
  }
  final names = List.filled(files.length, '');
  var inApp = '';
  for (final MapEntry(key: name, value: units) in joined.entries) {
    final code = [for (final i in units) parts[files[i]]!.trim()].join('\n');
    if (name.isEmpty) {
      // A part that is there is not asked for.
      inApp = '$code\n';
      continue;
    }
    final file = write(name, '$code\n');
    for (final i in units) {
      names[i] = file;
    }
  }
  return inApp +
      main.replaceFirst(_partFiles, 'deferredPartUris:${jsonEncode(names)}');
}

/// [main] without the engine's tables of Google's faces (font_fallback_data.dart),
/// and the script that puts them where it now looks: `mitlistFaces`, which
/// index.html starts out empty but for the one face that Flutter 3.44 wants to
/// find as it starts.
(String, String) _withoutGooglesFaces(String main) {
  final list = RegExp(
          r'([\w$]+\.[\w$]+)\(\[((?:(?:new )?[\w$]+\.[\w$]+\("Noto [^"]*","[^"]*"\),?){100,})\]')
      .firstMatch(main);
  final sets = RegExp(r'"[0-9a-z,]{40000,}"').allMatches(main).singleOrNull;
  final ranges = RegExp(r'"[0-9a-zA-Z]{40000,}"').allMatches(main).singleOrNull;
  if (list == null || sets == null || ranges == null) {
    // Another Flutter: the app is 80 KB larger and as good.
    stderr.writeln('The engine has its tables of Google\'s faces elsewhere: '
        'they stay in the app (tool/finish_web_build.dart).');
    return (main, 'self.mitlistFaces=[[],"",""];\n');
  }
  final make = list[2]!.substring(0, list[2]!.indexOf('('));
  final names = [
    for (final face in RegExp('"([^"]*)","([^"]*)"').allMatches(list[2]!))
      [face[1], face[2]],
  ];
  return (
    main
        .replaceFirst(
            list[0]!, '${list[1]}(mitlistFaces[0].map(f=>$make(f[0],f[1]))')
        .replaceFirst(sets[0]!, 'mitlistFaces[1]')
        .replaceFirst(ranges[0]!, 'mitlistFaces[2]'),
    'self.mitlistFaces=[${jsonEncode(names)},${sets[0]},${ranges[0]}];\n',
  );
}

final _partHashes = RegExp(r'deferredPartHashes:\s*(\[[^\]]*\])');
final _partFiles = RegExp(r'deferredPartUris:\s*(\[[^\]]*\])');

/// The parts of the app as dart2js lists them: which files each one needs.
(Map<String, List<int>>, List<String>) _partsIn(String main) {
  final parts = RegExp(r'deferredLibraryParts:\s*(\{[^}]*\})').firstMatch(main);
  final files = _partFiles.firstMatch(main);
  if (parts == null || files == null) {
    throw StateError('main.dart.js does not list its parts');
  }
  return (
    {
      for (final part in RegExp(r'[{,]\s*"?(\w+)"?:\s*(\[[0-9,\s]*\])')
          .allMatches(parts[1]!))
        part[1]!: (jsonDecode(part[2]!) as List).cast<int>(),
    },
    (jsonDecode(files[1]!) as List).cast<String>(),
  );
}

/// The files of [libraries]: the page asks for the ones it knows will be
/// needed while the app itself is on its way.
Map<String, List<String>> _partsFor(String main, List<String> libraries) {
  final (parts, files) = _partsIn(main);
  return {
    for (final library in libraries)
      library: {
        for (final i in parts[library] ??
            (throw StateError('the app has no part "$library"')))
          if (files[i].isNotEmpty) files[i],
      }.toList(),
  };
}

/// The list of the fonts a first visit starts with, beside FontManifest.json.
const _firstFonts = 'FirstFonts';

/// Puts the web's cuts of the text faces in place of the full ones, and names
/// one of them Roboto: the engine otherwise fetches its own from Google
/// before the first frame, for text that names no face. Then the smaller cuts
/// the first list is drawn with, and which they are.
void _useWebFonts(Directory web) {
  final cuts = Directory('${web.path}/fonts');
  final manifestFile = File('${web.path}/assets/FontManifest.json');
  final manifest = (jsonDecode(manifestFile.readAsStringSync()) as List)
      .cast<Map<String, dynamic>>();
  if (!cuts.existsSync()) throw StateError('no fonts of the web in the build');
  for (final cut in cuts.listSync().whereType<File>()) {
    final full =
        File('${web.path}/assets/assets/fonts/${cut.uri.pathSegments.last}');
    if (!full.existsSync()) throw StateError('${cut.path} replaces nothing');
    cut.copySync(full.path);
  }
  const first = 'assets/fonts/first';
  Directory('${web.path}/assets/$first').createSync(recursive: true);
  for (final cut in Directory('${cuts.path}/first').listSync().cast<File>()) {
    cut.copySync('${web.path}/assets/$first/${cut.uri.pathSegments.last}');
  }
  cuts.deleteSync(recursive: true);
  final inter = manifest.firstWhere((f) => f['family'] == 'Inter');
  manifest
    ..removeWhere((f) => f['family'] == 'Roboto')
    ..add({'family': 'Roboto', 'fonts': inter['fonts']});
  final roboto = File('${web.path}/assets/fonts/fallback/Roboto-Regular.ttf');
  if (roboto.existsSync()) roboto.deleteSync();
  manifestFile.writeAsStringSync(jsonEncode(manifest));
  File('${web.path}/assets/$_firstFonts.json').writeAsStringSync(jsonEncode([
    for (final {'family': family, 'fonts': List fonts} in manifest)
      for (final font in fonts.cast<Map<String, dynamic>>())
        if ('$first/${(font['asset'] as String).split('/').last}' case final cut
            when File('${web.path}/assets/$cut').existsSync())
          {
            'family': family,
            'fonts': [
              {...font, 'asset': cut},
            ],
          },
  ]));
}

String _replaceOnce(String text, String from, String to) {
  final parts = text.split(from);
  if (parts.length != 2) {
    throw StateError(
        'expected "$from" once, found it ${parts.length - 1} times');
  }
  return parts.join(to);
}

String _attribute(String value) =>
    const HtmlEscape(HtmlEscapeMode.attribute).convert(value);

/// A script inside a page ends at the first closing tag, wherever it is.
/// Nor does a visitor's phone need the comments; only whole lines of them go,
/// so nothing inside a string does.
/// Asks for the app's code and fonts ahead of the loader. Where nobody is
/// signed in the page has two small questions first (invite_page.js), which
/// decide what it draws: on a slow line the answers would come behind 1.5 MB
/// asked for before them. So the files wait for them, a second at most.
///
/// It also settles what draws the app, before anything of that is fetched: our
/// own engine (24 KB, web_engine/README.md), or CanvasKit (1.5 MB) where a
/// browser lacks something ours cannot do without, on index_canvaskit.html, or
/// when ours did not come.
String _askForFiles(String code, String engine, String faces,
        List<String> fonts, List<String> firstFonts) =>
    '''
(function () {
  var asked, signedIn = true;
  try { signedIn = localStorage.getItem('flutter.user_data') !== null; } catch (_) {}
  function draws() {
    try {
      if (document.querySelector('meta[name="mitlist-engine"]')) return false;
      var canvas = document.createElement('canvas').getContext('2d');
      return !!(canvas.roundRect && canvas.createConicGradient &&
        canvas.fontKerning && Intl.Segmenter && [].at && window.DOMMatrix);
    } catch (_) {
      return false;
    }
  }
  // The first list is drawn with small cuts of the fonts; the whole ones come
  // with the rest of the app (lib/first/whole_fonts.dart). CanvasKit cannot
  // change a font for another.
  var ours = draws(), files = ${jsonEncode([code, ...fonts])};
  if (ours && !signedIn) {
    files = ${jsonEncode([code, ...firstFonts])};
    window.mitlistFonts = {first: '$_firstFonts.json', whole: 'FontManifest.json'};
  }
  window.mitlistFaces = [[['Noto Sans Symbols', '']], '', ''];
  window.mitlistEngine = new Promise(function (done) {
    var script = document.createElement('script');
    script.src = ours ? ${jsonEncode(engine)} : ${jsonEncode(faces)};
    script.onload = script.onerror = function () { done(); };
    document.head.appendChild(script);
  });
  window.mitlistFiles = function () {
    files.splice(0).forEach(function (file, i) {
      var link = document.createElement('link');
      link.rel = 'preload';
      if (i) {
        link.as = 'fetch';
        link.crossOrigin = 'anonymous';
        link.setAttribute('fetchpriority', 'low');
      } else {
        // Tells the loader when it has come.
        link.as = 'script';
        link.id = 'app-code';
        link.onload = link.onerror = function () { if (link.came) link.came(); };
      }
      link.href = file;
      document.head.appendChild(link);
    });
    asked();
  };
  mitlistFiles.asked = new Promise(function (now) { asked = now; });
  if (signedIn) mitlistFiles(); else setTimeout(mitlistFiles, 1000);
})();
''';

String _inline(String script) => script
    .replaceAll(RegExp(r'^[ \t]*(//.*)?\n', multiLine: true), '')
    .replaceAll('</script', r'<\/script')
    .replaceAll('<!--', r'<\!--');

String _hash(List<File> files, {String? relativeTo}) {
  var hash = _seed;
  for (final file in files) {
    if (relativeTo != null) {
      hash = _fnv(hash, utf8.encode(file.path.substring(relativeTo.length)));
    }
    hash = _fnv(hash, file.readAsBytesSync());
  }
  return _hex(hash);
}

String _text(String text) => _hex(_fnv(_seed, utf8.encode(text)));

// FNV-1a, 64 bits: names for a few hundred files, not a signature.
const _seed = 0xcbf29ce484222325;

int _fnv(int hash, List<int> bytes) {
  for (final byte in bytes) {
    hash = (hash ^ byte) * 0x100000001b3;
  }
  return hash;
}

String _hex(int hash) =>
    (hash.toUnsigned(64) >>> 16).toRadixString(16).padLeft(12, '0');
