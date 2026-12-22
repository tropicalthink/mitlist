import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'attachment_image.dart';

final Dio _client = Dio(BaseOptions(
  connectTimeout: const Duration(seconds: 15),
  receiveTimeout: const Duration(seconds: 60),
  responseType: ResponseType.bytes,
));

/// Web: a plain request, without the app's own headers (the URL is signed).
Future<Uint8List> fetchImageBytes(String url) async {
  final response = await _client.get<List<int>>(url);
  return Uint8List.fromList(response.data ?? const []);
}

/// The browser's own HTTP cache is keyed by URL and the server signs a new
/// one in every answer, so photos are kept here for the visit instead.
AttachmentImageDisk createImageDisk() => MemoryImageStore();
