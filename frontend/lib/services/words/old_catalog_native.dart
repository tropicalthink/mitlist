import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// The 48 MB catalogue versions before 1.2 unpacked on the device.
Future<void> deleteOldCatalog() async {
  final dir = await getApplicationSupportDirectory();
  for (final name in ['grocery_ref.sqlite', 'grocery_ref.sqlite.tmp']) {
    final file = File('${dir.path}/$name');
    if (file.existsSync()) await file.delete();
  }
}
