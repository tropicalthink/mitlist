import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// The web app's own drawing engine (web_engine/README.md), as far as it can be
/// held without a browser. web_engine/test compares it with CanvasKit in one.
void main() {
  test('web/engine.js is made from the sources as they are', () {
    final sources = Directory('web_engine/src').listSync().cast<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    final hash = sha256.convert([
      for (final source in sources) ...[
        ...utf8.encode(source.uri.pathSegments.last),
        ...source.readAsBytesSync(),
      ],
    ]);
    expect(
      File('web/engine.js').readAsLinesSync().first,
      contains('sources ${hash.toString().substring(0, 16)}.'),
      reason: 'after a change in web_engine/src: node web_engine/build.mjs',
    );
  });

  test('it is a small part of the first visit', () {
    final squeezed = gzip.encode(File('web/engine.js').readAsBytesSync());
    expect(squeezed.length, lessThan(28 * 1024));
  });

  final api = _canvasKitApi();
  test('everything Flutter can call is accounted for', () {
    final known = <String>{};
    for (final line in File('web_engine/calls.txt').readAsLinesSync()) {
      final match =
          RegExp(r'^(\S+) (?:has|given|unread|never) ([^:]+)').firstMatch(line);
      if (match == null) continue;
      for (final name in match[2]!.trim().split(' ')) {
        known.add('${match[1]} $name');
      }
    }
    final called = _calls(api!.readAsStringSync());
    expect(called.length, greaterThan(400),
        reason: 'is ${api.path} read right?');
    expect(
      called.difference(known),
      isEmpty,
      reason: 'Flutter calls something our engine may not have. Look at what '
          'it is for, add it to web_engine/src, and to web_engine/calls.txt',
    );
  }, skip: api == null ? 'this Flutter comes without its web engine' : false);
}

/// Flutter's list of what CanvasKit has, from its sources, or from what
/// `flutter precache --web` fetches.
File? _canvasKitApi() {
  final packages = jsonDecode(
    File('.dart_tool/package_config.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final flutter = (packages['packages'] as List)
      .cast<Map<String, dynamic>>()
      .firstWhere((package) => package['name'] == 'flutter');
  final root = Uri.parse('${flutter['rootUri']}/').resolve('../../');
  for (final path in [
    'engine/src/flutter/lib/web_ui/lib/src/engine',
    'bin/cache/flutter_web_sdk/lib/_engine/engine',
  ]) {
    final file =
        File.fromUri(root.resolve('$path/canvaskit/canvaskit_api.dart'));
    if (file.existsSync()) return file;
  }
  return null;
}

/// "SkCanvas drawRect" for every `external` member of [source], by the name it
/// has in JavaScript, constructors left out.
Set<String> _calls(String source) {
  final calls = <String>{
    for (final match
        in RegExp(r"window\.flutterCanvasKit\.([\w.]+)'").allMatches(source))
      'window.flutterCanvasKit ${match[1]}',
  };
  String? type, renamed;
  final lines = source.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    type = RegExp(r'^extension type (\w+)').firstMatch(line)?[1] ?? type;
    if (line.startsWith('}')) type = null;
    final js = RegExp(r"@JS\('([^']+)'\)").firstMatch(line);
    if (js != null) {
      renamed = js[1];
      continue;
    }
    final external =
        RegExp(r'^\s+external (?:static )?(?:factory )?(.*)').firstMatch(line);
    if (type != null && external != null) {
      var rest = external[1]!;
      for (var next = i + 1; !rest.contains(RegExp('[;(]')); next++) {
        rest += lines[next];
      }
      final name = renamed ??
          RegExp(r'\b[gs]et (\w+)').firstMatch(rest)?[1] ??
          RegExp(r'(\w+)\s*(?:<[^>]*>)?\(').firstMatch(rest)?[1] ??
          RegExp(r'(\w+);').firstMatch(rest)![1]!;
      if (name != type) calls.add('$type $name');
      renamed = null;
    } else if (line.trim().isNotEmpty &&
        !line.trimLeft().startsWith(RegExp('//|@'))) {
      renamed = null;
    }
  }
  return calls;
}
