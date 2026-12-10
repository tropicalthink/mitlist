import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/providers/outbox_provider.dart'
    show connectivityServiceProvider;
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/services/connectivity_service.dart';
import 'package:mitlist/storage/app_database.dart';

import 'fake_network.dart';
import 'fakes.dart' show FakeTokenStore;

/// The OS network interface as connectivity_plus reports it: wifi unless
/// [set] says otherwise.
class FakeInterface implements Connectivity {
  FakeInterface([this.results = const [ConnectivityResult.wifi]]);

  List<ConnectivityResult> results;
  final _changes = StreamController<List<ConnectivityResult>>.broadcast();

  void set(List<ConnectivityResult> next) {
    results = next;
    _changes.add(next);
  }

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => results;

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => _changes.stream;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// The app's real API client ([createApiClient], every interceptor) talking
/// through [net], with an in-memory database behind the response cache and
/// a real [ConnectivityService] whose reachability probe is [probe] (always
/// reachable unless given).
///
/// Services built from [container] (`listServiceProviderAsync` and the
/// like) get this client, so a test drives the real request path end to
/// end over a scripted bad network.
class ApiHarness {
  ApiHarness({
    FakeNetwork? net,
    Future<bool> Function()? probe,
    List<Override> overrides = const [],
  })  : net = net ?? FakeNetwork(),
        db = AppDatabase(DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        )) {
    connectivity = ConnectivityService(
      connectivity: interface,
      reachabilityProbe: probe ?? () async => true,
    );
    container = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      connectivityServiceProvider.overrideWithValue(connectivity),
      dioProvider.overrideWith((ref) =>
          createApiClient(ref, FakeTokenStore())..httpClientAdapter = this.net),
      ...overrides,
    ]);
  }

  final FakeNetwork net;
  final AppDatabase db;
  final FakeInterface interface = FakeInterface();
  late final ConnectivityService connectivity;
  late final ProviderContainer container;

  Dio get dio => container.read(dioProvider);

  Future<void> dispose() async {
    container.dispose();
    connectivity.dispose();
    await db.close();
  }
}

/// The error [request] fails with; fails the test when it succeeds.
Future<DioException> failureOf(Future<Object?> request) async {
  try {
    await request;
  } on DioException catch (e) {
    return e;
  }
  throw StateError('expected the request to fail');
}
