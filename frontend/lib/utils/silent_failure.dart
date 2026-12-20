import 'package:mitlist/services/error_reporter.dart';
import 'package:mitlist/utils/connection_trouble.dart';

/// Tells the developer about a failure the person cannot act on and keeps the
/// quiet fallback. Connection trouble is expected offline, so it is not sent.
void reportSilentFailure(Object error, StackTrace stackTrace) {
  if (isConnectionTrouble(error)) return;
  ErrorReporter().captureException(error, stackTrace: stackTrace);
}
