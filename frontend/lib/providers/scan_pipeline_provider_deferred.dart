import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/scan/scan_pipeline_service.dart' show ScanPipelineService;
import 'scan_pipeline_provider_direct.dart' deferred as scan;

/// Reads a photographed shopping list. In a browser the reader and its image
/// code load when a photo is taken.
final scanPipelineProvider = FutureProvider<ScanPipelineService>((ref) async {
  await scan.loadLibrary();
  return ref.watch(scan.scanPipelineProvider.future);
});
