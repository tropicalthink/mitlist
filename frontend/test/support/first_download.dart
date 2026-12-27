import 'dart:io';

/// What a first visit waits for before somebody can write a line:
/// `main.dart.js` holds every library reached from main.dart without a
/// `deferred` import. This walks those imports as the web build sees them, so
/// one import added in the wrong place fails here and not as a slower first
/// load nobody notices.
Map<String, String> reachedOnWeb(String entry) {
  final reachedFrom = <String, String>{entry: ''};
  final queue = [entry];
  final directive = RegExp(
      r"^(?:import|export|part)\s+('[^']+'(?:\s+if\s*\([^)]*\)\s*'[^']+')*)([^;]*);",
      multiLine: true);
  while (queue.isNotEmpty) {
    final file = queue.removeLast();
    if (file.startsWith('package:')) continue;
    for (final m in directive.allMatches(File(file).readAsStringSync())) {
      if (m[2]!.contains('deferred as')) continue;
      final uris = RegExp(r"'([^']+)'").allMatches(m[1]!).map((u) => u[1]!);
      final onWeb =
          RegExp(r"dart\.library\.(?:js_interop|js_util|html)\)\s*'([^']+)'")
              .firstMatch(m[1]!);
      final uri = onWeb?[1] ?? uris.first;
      if (uri.startsWith('dart:')) continue;
      final target = uri.startsWith('package:mitlist/')
          ? 'lib/${uri.substring('package:mitlist/'.length)}'
          : uri.startsWith('package:')
              ? uri
              : File(file).parent.uri.resolve(uri).path;
      if (reachedFrom.containsKey(target)) continue;
      reachedFrom[target] = file;
      queue.add(target);
    }
  }
  return reachedFrom;
}
