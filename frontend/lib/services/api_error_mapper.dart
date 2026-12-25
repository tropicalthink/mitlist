import 'package:dio/dio.dart';

import '../exceptions.dart';

/// Exception that carries a clean, user-facing message.
class ApiException implements Exception {
  final String message;

  /// The verbatim message the backend sent in its error payload, if any.
  /// UI-layer mappers prefer this over a generic fallback.
  final String? serverMessage;

  /// The underlying transport error, so UI-layer mappers can still
  /// localize network/status failures.
  final DioException? cause;

  /// The backend's stable error code (`email_unverified`, `conflict`, ...),
  /// for the few refusals a screen acts on rather than displays.
  final String? code;

  const ApiException(
    this.message, {
    this.serverMessage,
    this.cause,
    this.code,
  });

  /// True when the backend refused because the household needs premium
  /// (HTTP 402). Callers show the premium sheet instead of a plain error.
  bool get isPaymentRequired => cause?.response?.statusCode == 402;

  /// True when the credentials were right but the address is unproven.
  /// Callers open the verification step instead of showing an error.
  bool get isEmailUnverified => code == 'email_unverified';

  /// With [isEmailUnverified]: the reference to the pending sign-up the
  /// credentials matched, for the verify step's resend and code.
  String? get claim {
    final data = cause?.response?.data;
    return data is Map<String, dynamic> ? data['claim'] as String? : null;
  }

  /// True when the server has no email provider, so it cannot send the code
  /// the action depends on (a password reset). Callers say so plainly.
  bool get isEmailUnavailable => code == 'email_unavailable';

  /// With [isEmailUnavailable]: true when the server usually can send email
  /// and only cannot at the moment, so trying again later helps.
  bool get isEmailDown {
    final data = cause?.response?.data;
    return isEmailUnavailable &&
        data is Map<String, dynamic> &&
        data['reason'] == 'right_now';
  }

  @override
  String toString() => message;
}

/// Who answered in our server's place; see [NotOurServer].
enum ForeignAnswerKind {
  /// A page or redirect instead of our answer: a hotel, train or shop wifi
  /// sending its sign-in page, a network blocking the server. Signing in to
  /// the wifi often fixes it.
  intercepted,

  /// A proxy or CDN in front of our server says it cannot reach it (502, 503,
  /// 504 without our error body, or an HTML error page).
  gateway,
}

/// The error a [DioException] of type [DioExceptionType.connectionError]
/// carries when the API client got an answer that did not come from our
/// server. Such an answer says nothing about the request, so everything
/// downstream treats it like a failed connection: the saved copy is served,
/// the server counts as unreachable and a queued write keeps its attempts.
class NotOurServer implements Exception {
  const NotOurServer(this.kind, this.statusCode);

  final ForeignAnswerKind kind;

  /// The status the foreign answer came with, for logs.
  final int? statusCode;

  @override
  String toString() => 'NotOurServer(${kind.name}, $statusCode)';
}

/// The wait our server asked for with `Retry-After` (whole seconds; the
/// HTTP-date form is not sent by our server and is ignored), at most ten
/// minutes so a bad header cannot stop sync for long. Null without one.
Duration? retryAfterOf(Response<dynamic>? response) {
  final value = response?.headers.value('retry-after');
  final seconds = value == null ? null : int.tryParse(value.trim());
  if (seconds == null || seconds < 0) return null;
  return Duration(seconds: seconds.clamp(0, 600));
}

Exception apiException(DioException e) => ApiException(
      ApiErrorMapper.fromDio(e),
      serverMessage: ApiErrorMapper.serverMessage(e),
      cause: e,
      code: ApiErrorMapper.serverCode(e),
    );

/// Maps backend error responses and network failures into stable,
/// user-facing error messages.
class ApiErrorMapper {
  /// The backend's specific plain-language message, or null when the
  /// response carried none (e.g. pure network failures). Limited to 4xx:
  /// 5xx bodies say "internal server error", which is worse than the
  /// localized fallback.
  static String? serverMessage(DioException e) {
    final status = e.response?.statusCode;
    if (status == null || status >= 500) return null;
    final data = e.response?.data;
    if (data is Map<String, dynamic>) {
      final message = data['message']?.toString();
      if (message != null && message.isNotEmpty) return message;
    }
    return null;
  }

  /// The backend's stable error code from the payload, or null.
  static String? serverCode(DioException e) {
    final data = e.response?.data;
    if (data is Map<String, dynamic>) {
      final code = data['error']?.toString();
      if (code != null && code.isNotEmpty && code != 'ok') return code;
    }
    return null;
  }

  static String fromDio(DioException e) {
    // 1. Try backend error response first.
    final data = e.response?.data;
    if (data is Map<String, dynamic>) {
      final code = data['error']?.toString();
      final message = data['message']?.toString();

      // Prefer the backend's specific plain-language message when available.
      if (message != null && message.isNotEmpty) {
        return message;
      }

      if (code != null && code != 'ok') {
        final mapped = _codeMessages[code];
        if (mapped != null) return mapped;
      }
    }

    final foreign = e.error;
    if (foreign is NotOurServer) {
      return foreign.kind == ForeignAnswerKind.gateway
          ? 'Something went wrong on our end. Please try again.'
          : 'This network wants you to sign in first.';
    }

    // 2. Fall back to HTTP status.
    switch (e.response?.statusCode) {
      case 400:
        return 'Invalid request';
      case 401:
        return 'Your session expired. Please sign in again.';
      case 402:
        return 'This household needs premium to add more members.';
      case 403:
        return 'You don\'t have permission to do that.';
      case 404:
        return 'Not found.';
      case 409:
        return 'That already exists.';
      case 422:
        return 'Please check your input and try again.';
      case 429:
        return 'Too many requests. Please wait a moment.';
      case 500:
      case 502:
      case 503:
        return 'Something went wrong on our end. Please try again.';
    }

    // 3. Network-level errors.
    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.sendTimeout) {
      return 'Request timed out. Please check your connection.';
    }
    if (e.type == DioExceptionType.connectionError) {
      return 'Network error. Please check your connection.';
    }
    if (e.type == DioExceptionType.cancel) {
      return 'Request was cancelled.';
    }

    return 'Something went wrong. Please try again.';
  }

  static const _codeMessages = <String, String>{
    'not_found': 'Not found.',
    'permission_denied': 'You don\'t have permission to do that.',
    'validation_error': 'Please check your input and try again.',
    'conflict': 'That already exists.',
    'unauthorized': 'Your session expired. Please sign in again.',
    'internal_error': 'Something went wrong on our end. Please try again.',
  };
}

/// Whether the server knows no such invite: a code that never was, or one to
/// a household since deleted. A server without the lookup answers a bare 404
/// instead, which says nothing about the code.
bool isUnknownInvite(Object error) =>
    error is ApiException && error.code == 'not_found';

/// Whether the server answered that there is nothing here for this person:
/// what was asked for does not exist, or is a household's they do not live in.
bool isGoneError(Object error) {
  final cause = error is ApiException ? error.cause : error;
  return error is NotFoundException ||
      cause is DioException &&
          const {403, 404}.contains(cause.response?.statusCode);
}
