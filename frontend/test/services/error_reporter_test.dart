import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/error_reporter.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

SentryFlutterOptions _configured() {
  final options = SentryFlutterOptions();
  ErrorReporter.configure(
    options,
    dsn: 'https://public@glitchtip.example/1',
    environment: 'production',
  );
  return options;
}

void main() {
  test('without a DSN the app runs and nothing is reported', () async {
    var ran = false;
    await ErrorReporter.start(() => ran = true, dsn: '');

    expect(ran, isTrue);
    expect(Sentry.isEnabled, isFalse);
    expect(ErrorReporter().isEnabled, isFalse);
    ErrorReporter().captureException(StateError('x'));
    ErrorReporter().noteRoute('/lists/:listId');
  });

  test('reports carry environment and no default personal data', () {
    final options = _configured();

    expect(options.environment, 'production');
    expect(options.sendDefaultPii, isFalse);
    expect(options.attachScreenshot, isFalse);
    expect(options.tracesSampleRate, isNull);
  });

  test('a report keeps the error and loses who, where and what', () async {
    final options = _configured();
    final event = SentryEvent(
      message: SentryMessage(
        'sign-in failed for ana@example.com',
        params: ['ana@example.com'],
      ),
      exceptions: [
        SentryException(
          type: 'SqliteException',
          value: 'UNIQUE constraint failed: list_items.id\n'
              '  Causing statement: INSERT INTO list_items VALUES (?, ?), '
              'parameters: oat milk, 2',
        ),
        SentryException(
          type: 'DioException',
          value:
              'GET https://api.example/lists/42/items?token=abc123#handoff=xyz '
              'Authorization: Bearer abc.def.ghi '
              'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.c2lnbmF0dXJl',
        ),
      ],
      user: SentryUser(id: 'u1', email: 'ana@example.com', name: 'Ana'),
      request: SentryRequest(
        url: 'https://api.example/auth/me?code=1',
        cookies: 'session=1',
      ),
      serverName: "Ana's phone",
      breadcrumbs: [
        Breadcrumb(category: 'console', message: 'added oat milk'),
        Breadcrumb.http(url: Uri.parse('https://api.example/x'), method: 'GET'),
        Breadcrumb(
          category: ErrorReporter.routeCategory,
          message: '/lists/:listId',
          data: {'location': '/lists/42?invite=abc'},
        ),
      ],
    );
    event.contexts.device = SentryDevice(name: "Ana's phone", model: 'Pixel');

    final sent = await options.beforeSend!(event, Hint());
    final json = jsonEncode(sent!.toJson());

    for (final secret in [
      'ana@example.com',
      'Ana',
      'oat milk',
      'abc123',
      'xyz',
      'abc.def.ghi',
      'eyJhbGci',
      'session=1',
      'invite=abc',
    ]) {
      expect(json, isNot(contains(secret)), reason: secret);
    }
    expect(json, contains('UNIQUE constraint failed: list_items.id'));
    expect(json, contains('https://api.example/lists/42/items'));
    expect(json, contains('Pixel'));
    expect(
      sent.breadcrumbs!.map((crumb) => crumb.message),
      ['/lists/:listId'],
    );
  });

  test('only route breadcrumbs are recorded', () {
    final options = _configured();
    final keep = options.beforeBreadcrumb!;

    expect(
        keep(Breadcrumb(category: 'console', message: 'hi'), Hint()), isNull);
    expect(
      keep(
        Breadcrumb.http(url: Uri.parse('https://api.example/x'), method: 'GET'),
        Hint(),
      ),
      isNull,
    );
    expect(
      keep(Breadcrumb(category: 'navigation', message: '/lists/42'), Hint()),
      isNull,
    );
    final route = keep(
      Breadcrumb(
        category: ErrorReporter.routeCategory,
        message: '/money',
        data: {'from': '/home'},
      ),
      Hint(),
    );
    expect(route?.message, '/money');
    expect(route?.data, isNull);
  });
}
