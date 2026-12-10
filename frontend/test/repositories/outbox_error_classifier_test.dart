import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/repositories/outbox_error_classifier.dart';
import 'package:mitlist/services/api_error_mapper.dart';

import '../support/fakes.dart';

void main() {
  group('classifyOutboxError —', () {
    test('service-wrapped errors preserve their retry classification', () {
      for (final error in [
        fakeDioException(statusCode: 503),
        fakeDioException(statusCode: 403),
        DioException(
            requestOptions: RequestOptions(path: '/chores'),
            type: DioExceptionType.connectionError),
      ]) {
        expect(classifyOutboxError(apiException(error)),
            classifyOutboxError(error));
      }
    });
    test('4xx (non-409/429) are permanent', () {
      for (final code in [400, 403, 404, 422]) {
        expect(classifyOutboxError(fakeDioException(statusCode: code)),
            equals(OutboxErrorDisposition.permanent),
            reason: 'status $code should be permanent');
      }
    });

    test('401 is about the session, so it spends no attempt', () {
      // Reaches the drainer only when the token refresh could not renew the
      // session; the op itself was never judged by the server.
      expect(classifyOutboxError(fakeDioException(statusCode: 401)),
          equals(OutboxErrorDisposition.unreachable));
      expect(
          classifyOutboxError(apiException(fakeDioException(statusCode: 401))),
          equals(OutboxErrorDisposition.unreachable));
    });

    test('409 carrying the server row is a conflict (resolution UI)', () {
      expect(
          classifyOutboxError(fakeDioException(statusCode: 409, data: {
            'error': 'conflict',
            'current': {'id': 'x', 'name': 'Milk'},
          })),
          equals(OutboxErrorDisposition.conflict));
    });

    test('bare 409 (idempotency replay / uniqueness) is permanent', () {
      // No `current` state means there is nothing for the user to resolve;
      // recording it as a conflict pinned the review banner forever.
      expect(classifyOutboxError(fakeDioException(statusCode: 409)),
          equals(OutboxErrorDisposition.permanent));
    });

    test('409 with Retry-After (replay still processing) spends no attempt',
        () {
      final requestOptions = RequestOptions(path: '/fake');
      final error = DioException(
        requestOptions: requestOptions,
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: requestOptions,
          statusCode: 409,
          data: 'request with this idempotency key is still processing',
          headers: Headers.fromMap({
            'retry-after': ['2'],
          }),
        ),
      );
      // The same op sent again after a lost reply, while the first send
      // still runs: it resolves on its own.
      expect(classifyOutboxError(error),
          equals(OutboxErrorDisposition.unreachable));
    });

    test('a server that did not judge the op spends no attempt', () {
      // Timed out reading the request, rate limiting, or a gateway saying
      // the server is down: retried with backoff, never dead-lettered.
      for (final code in [408, 429, 502, 503, 504]) {
        expect(classifyOutboxError(fakeDioException(statusCode: code)),
            equals(OutboxErrorDisposition.unreachable),
            reason: 'status $code');
      }
    });

    test('a server error answering the op is transient', () {
      expect(classifyOutboxError(fakeDioException(statusCode: 500)),
          equals(OutboxErrorDisposition.transient));
    });

    test('transport failures are unreachable, not transient', () {
      // Both retry, but only `transient` spends an attempt. A request that
      // never reached a server is evidence about the network, not the op —
      // counting it dead-letters good writes made offline.
      for (final type in [
        DioExceptionType.connectionError,
        DioExceptionType.connectionTimeout,
        DioExceptionType.cancel,
        // A captive portal breaking TLS: a write made on hotel wifi was lost.
        DioExceptionType.badCertificate,
      ]) {
        expect(
          classifyOutboxError(
            DioException(requestOptions: RequestOptions(path: '/'), type: type),
          ),
          equals(OutboxErrorDisposition.unreachable),
          reason: '$type never reached the server',
        );
      }
    });

    test('stalls spend no attempt', () {
      // One bar in a supermarket stalls many requests; ten of them used to
      // dead-letter a good write. The idempotency key makes the retry safe
      // even when the server applied the first send.
      for (final type in [
        DioExceptionType.sendTimeout,
        DioExceptionType.receiveTimeout,
      ]) {
        expect(
          classifyOutboxError(
            DioException(requestOptions: RequestOptions(path: '/'), type: type),
          ),
          equals(OutboxErrorDisposition.unreachable),
          reason: '$type',
        );
      }
    });

    test('non-Dio exception is permanent', () {
      expect(classifyOutboxError(StateError('boom')),
          equals(OutboxErrorDisposition.permanent));
    });
  });
}
