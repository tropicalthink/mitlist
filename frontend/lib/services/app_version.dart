import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// This build's version as pubspec.yaml names it ("1.0.5+18"), read from the
/// installed app so it cannot drift from the release.
Future<String> appVersion() async {
  // A browser asks the web server for version.json, and the package looks for
  // it beside the build's assets, which have an address of their own.
  final info =
      await PackageInfo.fromPlatform(baseUrl: kIsWeb ? Uri.base.origin : null);
  return info.buildNumber.isEmpty
      ? info.version
      : '${info.version}+${info.buildNumber}';
}

final appVersionProvider = FutureProvider<String>((ref) => appVersion());
