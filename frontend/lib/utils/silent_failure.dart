/// Tells the developer about a failure the person cannot act on and keeps the
/// quiet fallback. Connection trouble is expected offline, so it is not sent
/// (services/error_reporter.dart).
void reportSilentFailure(Object error, StackTrace stackTrace) {
  if (_report case final report?) return report(error, stackTrace);
  if (_early.length < 20) _early.add((error, stackTrace));
}

void Function(Object error, StackTrace stackTrace)? _report;
final _early = <(Object, StackTrace)>[];

/// Hands [report] every failure from here on, and those there were before: in
/// a browser the first screen is drawn before what reports is there.
void reportFailuresTo(
    void Function(Object error, StackTrace stackTrace) report) {
  _report = report;
  for (final (error, stackTrace) in _early) {
    report(error, stackTrace);
  }
  _early.clear();
}
