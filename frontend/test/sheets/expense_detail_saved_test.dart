import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/services/api_client.dart' show dioProvider;
import 'package:mitlist/services/response_cache_interceptor.dart';
import 'package:mitlist/sheets/expense_detail_sheet.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/frame_clock.dart';

const _base = 'https://api.test/api/v1';
const _group = '11111111-1111-1111-1111-111111111111';
const _expense = '22222222-2222-2222-2222-222222222222';
const _latency = Duration(seconds: 1);

Map<String, dynamic> _split(String id, String user) => {
      'id': id,
      'expense_id': _expense,
      'user_id': user,
      'amount': 1250,
      'is_settled': false,
      'created_at': '2026-01-01T12:00:00Z',
    };

class _MemoryStore implements ResponseCacheStore {
  final rows = <String, CachedResponseBody>{};

  @override
  Future<CachedResponseBody?> read(String key) async => rows[key];

  @override
  Future<void> write(String key, int statusCode, String bodyJson,
      {String? etag}) async {
    rows[key] = CachedResponseBody(
      statusCode: statusCode,
      bodyJson: bodyJson,
      updatedAt: DateTime.now(),
    );
  }
}

/// The server, one second away; Ben has joined the split since last visit.
class _SlowServer implements HttpClientAdapter {
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    await Future<void>.delayed(_latency);
    final body = options.uri.path.endsWith('/splits')
        ? [_split('s1', 'ana'), _split('s2', 'ben')]
        : <Object>[];
    return ResponseBody.fromString(jsonEncode(body), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  testWidgets(
      'an expense opened before shows its splits at once, then the fresh ones',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final server = _SlowServer();
    final store = _MemoryStore();
    final dio = Dio(BaseOptions(baseUrl: _base))
      ..httpClientAdapter = server
      ..interceptors.add(ResponseCacheInterceptor(store: () => store));
    // Last visit's answers, as the response cache keeps them.
    await store.write('GET $_base/expenses/$_expense/splits', 200,
        jsonEncode([_split('s1', 'ana')]));
    await store.write(
        'GET $_base/expenses/$_expense/receipts?group_id=$_group', 200, '[]');
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    final container =
        ProviderContainer(overrides: [dioProvider.overrideWithValue(dio)]);
    addTearDown(container.dispose);
    final service = await container.read(financeServiceProviderAsync.future);
    final repo = FinanceRepository(db: db, remote: service, autoSync: false);

    await tester.pumpWidget(ProviderScope(
      overrides: [financeRepositoryProvider.overrideWith((ref) async => repo)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: ExpenseDetailSheet(
              groupId: _group,
              expenseId: _expense,
              description: 'Groceries',
              amountLabel: '25.00',
              payer: 'Ana',
              date: DateTime.utc(2026, 1, 1, 12),
              notes: 'Milk 2.50\nWine 9.00',
              currency: 'EUR',
              userLabels: const {'ana': 'Ana Lima', 'ben': 'Ben Ode'},
            ),
          ),
        ),
      ),
    ));

    bool shows(String text) => find.text(text).evaluate().isNotEmpty;
    final savedMs = await pumpUntil(tester, () => shows('Ana Lima'));
    final freshMs = await pumpUntil(tester, () => shows('Ben Ode')) + savedMs;
    // ignore: avoid_print
    print('B6 expense detail: splits $savedMs ms, fresh $freshMs ms, '
        '${server.requests} requests');

    // Who paid, when, and what was written with it.
    expect(shows('Paid by Ana · Thu, Jan 1'), isTrue);
    expect(shows('Milk 2.50\nWine 9.00'), isTrue);

    expect(savedMs, lessThanOrEqualTo(16));
    expect(freshMs, lessThanOrEqualTo(_latency.inMilliseconds + 16));
  });
}
