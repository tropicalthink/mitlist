import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/oauth_provider.dart';
import 'api_client.dart';

/// One thing the server looked at (backend/internal/selfhost/checks.go).
/// [code] names the sentence for it, [data] is what goes into that sentence.
class ServerCheck {
  const ServerCheck({
    required this.id,
    required this.state,
    required this.code,
    this.data = const {},
  });

  factory ServerCheck.fromJson(Map<String, dynamic> json) => ServerCheck(
        id: json['id'] as String? ?? '',
        state: json['state'] as String? ?? 'unknown',
        code: json['code'] as String? ?? '',
        data: (json['data'] as Map?)?.cast<String, dynamic>() ?? const {},
      );

  final String id;

  /// `ok`, `off` (not set up, which is fine), `unknown`, `warn`, `fail`.
  final String state;
  final String code;
  final Map<String, dynamic> data;

  bool get needsYou => state == 'warn' || state == 'fail';
}

/// How a self-hosted server is, for the person who runs it. Everyone else
/// gets a 404, as from a server without the page.
class ServerStatusService {
  ServerStatusService(this._dio);

  final Dio _dio;

  /// The checks, or null when this person does not run the server.
  Future<List<ServerCheck>?> status({bool fresh = false}) async {
    try {
      final r = await _dio.get(
        '/server/status',
        queryParameters: {if (fresh) 'fresh': '1'},
      );
      final data = r.data;
      return [
        if (data is Map)
          for (final c in data['checks'] as List? ?? const [])
            ServerCheck.fromJson((c as Map).cast<String, dynamic>()),
      ];
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<void> backUp() => _dio.post('/server/backups');
}

final serverStatusServiceProvider = Provider<ServerStatusService>(
    (ref) => ServerStatusService(ref.watch(dioProvider)));

/// The server's checks for its owner; null for everyone else, and never
/// asked of a server that does not say it has them (`server_status`).
final serverStatusProvider =
    FutureProvider.autoDispose<List<ServerCheck>?>((ref) async {
  final answer = await ref.watch(serverProvidersAnswerProvider.future);
  if (answer?['server_status'] != true) return null;
  return ref.watch(serverStatusServiceProvider).status();
});
