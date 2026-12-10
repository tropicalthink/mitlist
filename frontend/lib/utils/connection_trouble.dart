import 'dart:io' show IOException;

import 'package:dio/dio.dart';

import '../services/api_error_mapper.dart';

/// True when a failed *read* tells nothing about the data asked for: the
/// request never reached the server, the link stalled before an answer (one
/// bar in a supermarket), or something on the way answered instead of the
/// server (a proxy's 502/503/504 page, a captive portal). A screen showing
/// its saved copy keeps it quietly; the bar already says the app is offline
/// or could not update.
///
/// Reads, and uploads whose second try can only store the same file again.
/// Other writes that timed out may have been applied, which is why the
/// outbox has its own, stricter classifier.
bool isConnectionTrouble(Object error) {
  final cause = error is ApiException ? error.cause ?? error : error;
  if (cause is IOException) return true;
  if (cause is! DioException) return false;
  switch (cause.type) {
    case DioExceptionType.connectionError:
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.cancel:
      return true;
    case DioExceptionType.badCertificate:
      return false;
    case DioExceptionType.unknown:
      return cause.response == null || cause.error is IOException;
    case DioExceptionType.badResponse:
      final status = cause.response?.statusCode;
      return status == null ||
          status == 408 ||
          status == 502 ||
          status == 503 ||
          status == 504;
  }
}
