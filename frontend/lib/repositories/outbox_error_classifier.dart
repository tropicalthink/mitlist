import 'package:dio/dio.dart';
import '../services/api_error_mapper.dart';

const int kOutboxMaxAttempts = 10;

/// Statuses from our server that are no verdict on the op, retried without
/// spending an attempt (see [classifyOutboxError]): the session (401), a
/// request the server timed out reading (408), rate limiting (429), a
/// gateway saying the server is down (502-504).
const Set<int> kOutboxNoVerdictStatuses = {401, 408, 429, 502, 503, 504};

/// Whether an answer of [status] is the server refusing the op, so nothing
/// it wrote landed: a 4xx that is a verdict, other than a 409 (a conflict,
/// or its key's answer once the body changed).
bool isOutboxRefusalStatus(int status) =>
    status >= 400 &&
    status < 500 &&
    status != 409 &&
    !kOutboxNoVerdictStatuses.contains(status);

/// How a failed outbox op should be treated.
///
/// [unreachable] is deliberately distinct from [transient]. Both mean "try
/// again later", but only [transient] counts toward [kOutboxMaxAttempts].
///
/// The attempt counter exists to give up on an op the *server* keeps
/// rejecting. Anything that is not the server judging the op is evidence
/// about the network or the server's load, not about the op, and counting it
/// dead-lettered good writes: ~50 seconds offline, ten stalls on one bar in a
/// supermarket, or ten minutes behind a hotel wifi's sign-in page each ended
/// in a permanent "Failed to save" for a change the server never refused.
/// Retrying those is safe because every op carries its idempotency key: a
/// write the server applied before the reply was lost is answered from the
/// key, not applied twice.
enum OutboxErrorDisposition { transient, unreachable, permanent, conflict }

OutboxErrorDisposition classifyOutboxError(Object error) {
  if (error is ApiException && error.cause != null) {
    return classifyOutboxError(error.cause!);
  }
  if (error is! DioException) return OutboxErrorDisposition.permanent;
  switch (error.type) {
    // Never got a connection, gave up before the server could answer, or
    // the exchange stalled (a reply lost on a weak link; the key makes the
    // retry safe), or a captive portal broke TLS. Answers that did not come
    // from our server arrive here too, as connection errors.
    case DioExceptionType.connectionError:
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.cancel:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.badCertificate:
      return OutboxErrorDisposition.unreachable;
    case DioExceptionType.badResponse:
    case DioExceptionType.unknown:
      break;
  }
  final status = error.response?.statusCode;
  // No response at all (an unwrapped SocketException and friends) — same
  // reasoning as the transport cases above: we never heard from a server.
  if (status == null) return OutboxErrorDisposition.unreachable;
  if (status == 409) {
    // Only a 409 carrying the server's current row is an edit conflict the
    // user can resolve ("keep mine" / "use theirs"). Other 409s — the
    // idempotency middleware's replay answers, domain uniqueness violations —
    // have nothing to review; recording them as conflicts pins the banner
    // forever. An in-flight replay ("still processing", the same op sent
    // again after a lost reply) sends Retry-After and resolves itself;
    // everything else won't succeed on retry.
    final data = error.response?.data;
    if (data is Map && data['current'] != null) {
      return OutboxErrorDisposition.conflict;
    }
    final retryAfter = error.response?.headers.value('retry-after');
    return retryAfter != null
        ? OutboxErrorDisposition.unreachable
        : OutboxErrorDisposition.permanent;
  }
  // A 401 that reaches the drainer is about the session, never the op: the
  // refresh interceptor already tried to renew it and either could not reach
  // the server (an expired access token on reconnect, the API mid-deploy) or
  // was refused, in which case the session is cleared and draining stops
  // until the next sign-in. Dead-lettering here turned every change made
  // offline into a "Failed to save" because a token expired meanwhile. A
  // 408, a 429 or a gateway saying the server is down judged nothing either.
  if (kOutboxNoVerdictStatuses.contains(status)) {
    return OutboxErrorDisposition.unreachable;
  }
  if (status >= 500) return OutboxErrorDisposition.transient;
  if (status >= 400) return OutboxErrorDisposition.permanent;
  return OutboxErrorDisposition.transient;
}
