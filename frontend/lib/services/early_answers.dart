import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../config/api_config.dart';
import 'early_answers_stub.dart'
    if (dart.library.js_interop) 'early_answers_web.dart';

/// What the page asked the server while the app was still on its way
/// (`early` in web/invite_page.js): the two questions the app starts with in
/// a browser that remembers nobody. Each answer is given once, to the first
/// who asks.
abstract final class EarlyAnswers {
  static bool _toldProviders = false;
  static bool _toldSignedOut = false;

  /// The page has just heard that this browser has no session, so the app
  /// need not ask before it shows its first screen.
  static Future<bool> signedOut() async {
    if (_toldSignedOut) return false;
    _toldSignedOut = true;
    return await _in(pageSignedOut(_api)) ?? false;
  }

  /// The answer to `/oauth/providers`, or null to ask the server.
  static Future<Map<String, dynamic>?> providers() async {
    if (_toldProviders) return null;
    _toldProviders = true;
    final told = await _in(pageProviders(_api));
    return told == null ? null : jsonDecode(told) as Map<String, dynamic>;
  }

  /// A line that only hangs is the app's to deal with.
  static Future<T?> _in<T>(Future<T?>? answer) async =>
      answer?.timeout(const Duration(seconds: 2), onTimeout: () => null);

  static String get _api => '${ApiConfig.baseUrl}${ApiConfig.apiPrefix}';
}

/// Answers the app's first `/oauth/providers` with what the page heard. The
/// interceptors after it see an answer like any other, so it is kept for a
/// launch without a connection.
class EarlyAnswerInterceptor extends Interceptor {
  EarlyAnswerInterceptor([this._told = EarlyAnswers.providers]);

  final Future<Map<String, dynamic>?> Function() _told;

  @override
  void onRequest(
      RequestOptions options, RequestInterceptorHandler handler) async {
    final told = options.path == '/oauth/providers' ? await _told() : null;
    if (told == null) return handler.next(options);
    handler.resolve(
        Response(requestOptions: options, statusCode: 200, data: told), true);
  }
}
