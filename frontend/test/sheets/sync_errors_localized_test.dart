import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/last_sync_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/repositories/outbox_drainer.dart';
import 'package:mitlist/repositories/outbox_error_classifier.dart';
import 'package:mitlist/router.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/services/outbox_coordinator.dart';
import 'package:mitlist/sheets/failed_changes_sheet.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/widgets/offline_banner.dart';

import '../support/fakes.dart' show FakeConnectivityService;

// The sync-status and failed-changes sheets say why a change did not go
// through in the reader's language: the server's refusal and the app's own
// network wording were stored as English text and shown as they were.

DioException _answer(int status, [Object? data]) => DioException(
      requestOptions: RequestOptions(path: '/recipes/r1'),
      response: Response(
        requestOptions: RequestOptions(path: '/recipes/r1'),
        statusCode: status,
        data: data,
      ),
      type: DioExceptionType.badResponse,
    );

AppDatabase _memoryDb() => AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));

/// Queues a recipe delete [id] and sends it once to a server that answers
/// with [error].
Future<void> _sendRefused(AppDatabase db, String id, Exception error) async {
  await db.enqueueOutbox(
    id: id,
    type: 'deleteRecipe',
    payload: {'recipeId': id},
    entityType: 'recipe',
    entityId: id,
  );
  await OutboxDrainer(db).drain(
    types: const ['deleteRecipe'],
    where: (op) => op.id == id,
    handlers: {'deleteRecipe': (op, payload) async => throw error},
  );
}

Widget _app(AppDatabase db, Widget home,
        {OutboxState state =
            const OutboxState(status: OutboxStatus.error, failedCount: 3)}) =>
    ProviderScope(
      overrides: [
        failedOutboxOpsProvider
            .overrideWith((ref) => db.watchFailedOutboxOps()),
        pendingOutboxOpsProvider
            .overrideWith((ref) => db.watchPendingOutboxOps()),
        outboxStateProvider.overrideWith((ref) => Stream.value(state)),
        connectivityServiceProvider.overrideWithValue(
            FakeConnectivityService(initiallyOnline: false)),
        outboxCoordinatorProvider
            .overrideWith((ref) => Completer<OutboxCoordinator>().future),
        lastServerContactProvider.overrideWith((ref) =>
            Stream.value(DateTime.now().subtract(const Duration(minutes: 5)))),
      ],
      child: MaterialApp(
        navigatorKey: rootNavigatorKey,
        locale: const Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => Column(
          children: [
            const OfflineBanner(),
            Expanded(child: child!),
          ],
        ),
        home: home,
      ),
    );

void main() {
  final de = lookupAppLocalizations(const Locale('de'));

  testWidgets('failed changes say why in German', (tester) async {
    final db = _memoryDb();
    addTearDown(db.close);
    // A housemate's recipe: the server refuses, in English.
    await _sendRefused(
        db,
        'refused',
        apiException(_answer(403,
            {'error': 'permission_denied', 'message': 'permission denied'})));
    // Failed before this update, with the words the app stored then.
    for (final (id, words) in [
      ('old-offline', 'Network error. Please check your connection.'),
      ('old-server', 'title too long'),
    ]) {
      await db.enqueueOutbox(
          id: id, type: 'deleteRecipe', payload: {'recipeId': id});
      await db.markOutboxPermanentFailure(id,
          error: words, threshold: kOutboxMaxAttempts);
    }

    await tester.pumpWidget(_app(
      db,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showFailedChangesSheet(context),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text(de.errorNoPermission), findsOneWidget);
    expect(find.text(de.commonCheckConnection), findsOneWidget);
    expect(find.text(de.errorGenericRetry), findsOneWidget);
    expect(find.textContaining('permission'), findsNothing);
    expect(find.textContaining('Network error'), findsNothing);
    expect(find.text('title too long'), findsNothing);
  });

  testWidgets('a change still retrying says why in German', (tester) async {
    final db = _memoryDb();
    addTearDown(db.close);
    await _sendRefused(db, 'retrying', apiException(_answer(500)));

    await tester.pumpWidget(_app(
      db,
      const Scaffold(body: SizedBox.expand()),
      state: const OutboxState(status: OutboxStatus.offline, pendingCount: 1),
    ));
    await tester.pump();
    await tester.pump(kSyncBarSettle);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(OfflineBanner), warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(find.text(de.errorServerHiccup), findsOneWidget);
    expect(find.textContaining('Something went wrong'), findsNothing);
    rootNavigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
  });
}
