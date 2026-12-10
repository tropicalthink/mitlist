import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'list_provider.dart' show appDatabaseProvider;

/// When the app last heard from the server with data: the newest answer in
/// the response cache, which keeps the body of every read that succeeded
/// (refreshes included). Null before the first one on this device. What a
/// saved copy on screen is as old as.
final lastServerContactProvider = StreamProvider<DateTime?>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final newest = db.responseCaches.updatedAt.max();
  return (db.selectOnly(db.responseCaches)..addColumns([newest]))
      .map((row) => row.read(newest))
      .watchSingle();
});
