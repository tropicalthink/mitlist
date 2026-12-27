import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Flutter registers every plugin with a web side before the first frame, so
/// its code is in what a first visit waits for. All but these are registered
/// with the rest of the app (web_plugins/README.md).
const _atOnce = {
  'shared_preferences_web', // what the first frame reads
  // Next to nothing each.
  'connectivity_plus', 'flutter_timezone', 'sentry_flutter',
};

/// What no browser uses: Firebase and local notifications are for phones.
const _never = {
  'firebase_app_check_web', 'firebase_core_web', 'firebase_messaging_web', //
  'flutter_local_notifications_web',
};

void main() {
  final config = File('.dart_tool/package_config.json').absolute;
  final pubspecs = {
    for (final package
        in (jsonDecode(config.readAsStringSync()) as Map)['packages'] as List)
      (package as Map)['name'] as String: File.fromUri(config.uri
              .resolve('${package['rootUri']}/')
              .resolve('pubspec.yaml'))
          .readAsStringSync(),
  };
  String? said(String pubspec, String what) =>
      RegExp('^ +$what: "?([^\\s"]+)', multiLine: true).firstMatch(pubspec)?[1];
  // What Flutter would write into its registrant, by plugin.
  final plugins = {
    for (final MapEntry(key: name, value: pubspec) in pubspecs.entries)
      if (RegExp(r'^      web:\n(?:        .*\n)*?        pluginClass:',
              multiLine: true)
          .hasMatch('$pubspec\n'))
        name: said(pubspec, 'implements') ?? name,
  };

  test('a browser starts with the plugins the first frame needs', () {
    final stoodInFor = {
      for (final MapEntry(key: name, value: plugin) in plugins.entries)
        if (name.endsWith('_later')) plugin,
    };
    expect(stoodInFor, isNotEmpty);
    expect({
      for (final MapEntry(key: name, value: plugin) in plugins.entries)
        if (!name.endsWith('_later') && !stoodInFor.contains(plugin)) name,
    }, _atOnce);
  });

  test('the others are registered with the rest of the app', () {
    final rest = File('lib/first/web_plugins_web.dart').readAsStringSync();
    for (final name in plugins.keys) {
      if (name.endsWith('_later') || _atOnce.contains(name)) continue;
      final web =
          pubspecs[name]!.split(RegExp(r'^      web:', multiLine: true));
      final [file, type] = [
        for (final what in ['fileName', 'pluginClass']) said(web.last, what),
      ];
      final there = rest.contains("import 'package:$name/$file';") &&
          rest.contains('  $type.registerWith(registrar);');
      expect(there, !_never.contains(name), reason: name);
    }
  });
}
