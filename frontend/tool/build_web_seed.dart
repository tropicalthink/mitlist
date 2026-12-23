// Writes assets/grocery/seed_web.txt and seed_web.version.json, the grocery
// catalogue as the web app loads it (lib/services/grocery_web_seed.dart). Run
// after seed.json, off_aliases.json or store_aisles.json changed:
//
//   dart run tool/build_web_seed.dart
//
// test/services/grocery_seed_loader_test.dart fails when it is stale.
import 'dart:convert';
import 'dart:io';

import 'package:mitlist/services/grocery_web_seed.dart';

void main() {
  Map<String, dynamic> read(String name) =>
      jsonDecode(File('assets/grocery/$name').readAsStringSync())
          as Map<String, dynamic>;
  final seed = buildWebSeed(
    seed: read('seed.json'),
    offAliases: read('off_aliases.json'),
    storeAisles: read('store_aisles.json'),
  );
  File('assets/grocery/seed_web.txt').writeAsStringSync(seed.text);
  File('assets/grocery/seed_web.version.json')
      .writeAsStringSync('{"version": ${seed.version}}\n');
}
