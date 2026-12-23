import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/scan/scan_pipeline_service.dart';
import 'grocery_provider.dart';
import 'list_provider.dart';
import 'ocr_provider.dart';

/// Reads a photographed shopping list.
final scanPipelineProvider = FutureProvider<ScanPipelineService>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  return ScanPipelineService(
    db: db,
    resolver: ref.watch(canonicalResolverServiceProvider),
    ocr: ref.watch(ocrServiceProvider),
  );
});
