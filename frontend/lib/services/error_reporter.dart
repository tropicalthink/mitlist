import 'package:sentry_flutter/sentry_flutter.dart';

import '../config/error_reporting_config.dart';
import '../utils/connection_trouble.dart';
import '../utils/silent_failure.dart';

/// Crash and error reports to a GlitchTip (or Sentry) project.
///
/// Off unless the build sets `--dart-define=GLITCHTIP_DSN=...`: without a
/// DSN, Sentry is never initialised and nothing leaves the device. When on,
/// the SDK reports Flutter framework errors, uncaught errors from zones and
/// the platform dispatcher, and native crashes, tagged with the release
/// (`<package>@<version>+<build>`) and [ErrorReportingConfig.environment].
///
/// A report never names a person or shows household content: no user, no
/// request, no device name, and [scrubText] runs over every message.
/// Breadcrumbs are the route templates visited (`/lists/:listId`), nothing
/// else.
class ErrorReporter {
  static final ErrorReporter _instance = ErrorReporter._();
  factory ErrorReporter() => _instance;
  ErrorReporter._();

  static const routeCategory = 'route';

  String? _lastRoute;

  /// Runs [appRunner], inside Sentry when [dsn] is set.
  static Future<void> start(
    void Function() appRunner, {
    String dsn = ErrorReportingConfig.dsn,
  }) async {
    if (dsn.isEmpty) {
      reportFailuresTo((_, __) {});
      appRunner();
      return;
    }
    await SentryFlutter.init(
      (options) => configure(
        options,
        dsn: dsn,
        environment: ErrorReportingConfig.environment,
      ),
      appRunner: () {
        reportFailuresTo((error, stackTrace) {
          if (isConnectionTrouble(error)) return;
          ErrorReporter().captureException(error, stackTrace: stackTrace);
        });
        appRunner();
      },
    );
  }

  static void configure(
    SentryFlutterOptions options, {
    required String dsn,
    required String environment,
  }) {
    options
      ..dsn = dsn
      ..environment = environment
      ..sendDefaultPii = false
      ..tracesSampleRate = null
      ..enableAutoPerformanceTracing = false
      ..enableUserInteractionTracing = false
      ..enableAutoSessionTracking = false
      ..attachScreenshot = false
      ..enablePrintBreadcrumbs = false
      ..enableAutoNativeBreadcrumbs = false
      ..enableUserInteractionBreadcrumbs = false
      ..enableAppLifecycleBreadcrumbs = false
      ..enableWindowMetricBreadcrumbs = false
      ..enableBrightnessChangeBreadcrumbs = false
      ..enableTextScaleChangeBreadcrumbs = false
      ..enableMemoryPressureBreadcrumbs = false
      ..maxBreadcrumbs = 30
      ..beforeBreadcrumb = keepRouteBreadcrumbs
      ..beforeSend = scrubEvent;
  }

  bool get isEnabled => Sentry.isEnabled;

  void captureException(Object exception, {StackTrace? stackTrace}) {
    if (!Sentry.isEnabled) return;
    Sentry.captureException(exception, stackTrace: stackTrace);
  }

  /// Records a visit to [template], the route's pattern (`/lists/:listId`),
  /// never its location: a location carries ids and query parameters.
  void noteRoute(String template) {
    if (!Sentry.isEnabled || template.isEmpty || template == _lastRoute) {
      return;
    }
    _lastRoute = template;
    Sentry.addBreadcrumb(
      Breadcrumb(
          category: routeCategory, type: 'navigation', message: template),
    );
  }
}

Breadcrumb? keepRouteBreadcrumbs(Breadcrumb? crumb, Hint hint) {
  if (crumb == null || crumb.category != ErrorReporter.routeCategory) {
    return null;
  }
  return crumb..data = null;
}

SentryEvent? scrubEvent(SentryEvent event, Hint hint) {
  event
    ..user = null
    ..request = null
    ..serverName = null
    ..breadcrumbs = event.breadcrumbs
        ?.map((crumb) => keepRouteBreadcrumbs(crumb, hint))
        .whereType<Breadcrumb>()
        .toList();
  final device = event.contexts.device;
  if (device != null) {
    device
      ..name = null
      ..deviceUniqueIdentifier = null;
  }
  final message = event.message;
  if (message != null) {
    message
      ..formatted = scrubText(message.formatted)
      ..params = null;
  }
  for (final exception in event.exceptions ?? const <SentryException>[]) {
    final value = exception.value;
    if (value != null) exception.value = scrubText(value);
  }
  return event;
}

final _scrubbers = <(RegExp, String)>[
  // Drift's SqliteException lists the statement's arguments: item names,
  // notes, amounts.
  (RegExp(r'parameters:[^\n]*'), 'parameters: [redacted]'),
  (
    RegExp(r'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+'),
    '[token]',
  ),
  (RegExp(r'Bearer\s+\S+', caseSensitive: false), 'Bearer [redacted]'),
  // A query string or fragment can carry a token, a code or an email.
  (RegExp(r'''(https?://[^\s?#"'<>]+)[?#][^\s"'<>]*'''), r'$1'),
  (
    RegExp(
      r'''\b(token|access_token|refresh_token|password|secret|code|key|handoff)=[^&\s"']+''',
      caseSensitive: false,
    ),
    r'$1=[redacted]',
  ),
  (RegExp(r'''[^\s@"'<>(),;:]+@[^\s@"'<>(),;:]+\.[A-Za-z]{2,}'''), '[email]'),
];

/// Removes what could identify a person or show their household's content
/// from an error message.
String scrubText(String text) {
  var out = text;
  for (final (pattern, replacement) in _scrubbers) {
    out = replacement.contains(r'$1')
        ? out.replaceAllMapped(
            pattern,
            (m) => replacement.replaceFirst(r'$1', m.group(1)!),
          )
        : out.replaceAll(pattern, replacement);
  }
  return out;
}
