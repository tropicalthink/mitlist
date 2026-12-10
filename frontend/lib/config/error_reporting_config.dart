import 'package:flutter/foundation.dart';

/// Build-time settings for crash and error reports (`--dart-define`).
///
/// No DSN, no reporting: a self-hosted build sends nothing anywhere unless
/// its operator sets `GLITCHTIP_DSN` to a project of their own.
class ErrorReportingConfig {
  ErrorReportingConfig._();

  static const dsn = String.fromEnvironment('GLITCHTIP_DSN');

  static const _environment = String.fromEnvironment('ENVIRONMENT');

  /// A CI secret that is unset arrives as an empty but defined value, so the
  /// fallback lives here rather than in `defaultValue`.
  static String get environment => _environment.isNotEmpty
      ? _environment
      : (kReleaseMode ? 'production' : 'development');
}
