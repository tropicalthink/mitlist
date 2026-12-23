import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/providers/account_provider.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/notification_provider.dart';
import 'package:mitlist/services/api_client.dart';

/// Answers as the server does for [unread] unread notifications: an empty
/// inbox is `null` on a server up to 1.1.2.
class _Server implements HttpClientAdapter {
  int unread = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
          Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async =>
      ResponseBody.fromString(
        options.path.endsWith('unread-count') ? '{"count":$unread}' : 'null',
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Server server;
  late ProviderContainer container;

  setUp(() {
    server = _Server();
    container = ProviderContainer(overrides: [
      dioProvider.overrideWithValue(Dio()..httpClientAdapter = server),
      accountRepositoryProvider
          .overrideWith((ref) async => throw StateError('no queue')),
    ]);
    addTearDown(container.dispose);
  });

  // The inbox of someone new said "Couldn't load your notifications".
  test('an empty inbox is empty, not a failure', () async {
    final service =
        await container.read(notificationServiceProviderAsync.future);
    expect(await service.listNotifications(), isEmpty);
  });

  test('the bell starts at nothing for the next person who signs in', () async {
    container.listen(unreadNotificationCountProvider, (_, __) {});
    Future<int> badge() =>
        container.read(unreadNotificationCountProvider.future);
    container.read(authStateProvider.notifier).state = true;
    server.unread = 4;
    expect(await badge(), 4);

    container.read(authStateProvider.notifier).state = false;
    expect(await badge(), 0);

    server.unread = 1;
    container.read(authStateProvider.notifier).state = true;
    expect(await badge(), 1);
  });
}
