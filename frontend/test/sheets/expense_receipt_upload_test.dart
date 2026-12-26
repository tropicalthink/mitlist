// A receipt save closes the sheet after the local write; the receipt goes up
// in the background with its progress, and a failure, on the expense's row.

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/attachment_models.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/attachment_provider.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart'
    show connectivityServiceProvider;
import 'package:mitlist/repositories/attachment_repository.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/screens/money/expenses_controller.dart';
import 'package:mitlist/screens/money/widgets/expense_timeline_body.dart';
import 'package:mitlist/services/finance_service.dart';
import 'package:mitlist/sheets/expense_creation_sheet.dart';

import '../support/fakes.dart' as fakes;
import '../support/frame_clock.dart';
import 'expense_creation_sheet_test.dart'
    show FakeAuthService, FakeGroupService;

const _groupId = '11111111-1111-1111-1111-111111111111';
const _userId = '22222222-2222-2222-2222-222222222222';
const _localId = 'local-expense';
const _serverId = '55555555-5555-5555-5555-555555555555';

// Simulated network latencies (fake clock): what the save used to wait for.
const _syncLatency = Duration(milliseconds: 600);
const _uploadLatency = Duration(milliseconds: 1500);
const _attachLatency = Duration(milliseconds: 300);

/// Notes when the sheet is popped: the moment it starts to close.
class _Pops extends NavigatorObserver {
  int count = 0;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => count++;
}

/// The offline-first repository: the expense is local at once and gets its
/// server id when its queued create syncs.
class _Finance implements FinanceRepository {
  bool synced = false;

  @override
  Future<FinanceSummary?> getSummaryOnce(String groupId) async => null;

  @override
  Future<Expense> createExpenseOfflineFirst(CreateExpenseRequest req) async {
    return Expense(
      id: _localId,
      groupId: req.groupId,
      payerId: req.payerId,
      amount: req.amount,
      baseAmount: req.baseAmount,
      fxRate: req.fxRate,
      description: req.description,
      category: req.category,
      currency: req.currency,
      date: req.date,
      createdAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  Future<String?> syncExpenseNow(String expenseId) async {
    await Future<void>.delayed(_syncLatency);
    synced = true;
    return _serverId;
  }

  @override
  String resolveId(String id) => synced && id == _localId ? _serverId : id;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Attachments implements AttachmentRepository {
  int failuresLeft = 0;
  int uploads = 0;

  @override
  Future<Attachment> uploadAttachment({
    required String groupId,
    required String purpose,
    required String filename,
    required String contentType,
    required Uint8List bytes,
  }) async {
    await Future<void>.delayed(_uploadLatency);
    if (failuresLeft > 0) {
      failuresLeft--;
      throw StateError('upload failed');
    }
    uploads++;
    return Attachment(
      id: 'attachment-$uploads',
      groupId: groupId,
      userId: _userId,
      purpose: purpose,
      objectKey: 'k',
      contentType: contentType,
      byteSize: bytes.length,
      status: 'ready',
      createdAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Server implements FinanceService {
  final attached = <(String, String)>[];

  @override
  Future<void> attachExpenseReceipt({
    required String groupId,
    required String expenseId,
    required String attachmentId,
  }) async {
    await Future<void>.delayed(_attachLatency);
    attached.add((expenseId, attachmentId));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// A scanned receipt photo, read without touching the disk.
class _Receipt implements XFile {
  @override
  String get path => '/scans/receipt.jpg';

  @override
  Future<Uint8List> readAsBytes() async => Uint8List.fromList([1, 2, 3, 4]);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'current_group_id': _groupId});
  });

  final group = Group(
    id: _groupId,
    name: 'Test Household',
    description: 'Home base',
    memberCount: 1,
    currency: 'USD',
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );
  final user = User(
    id: _userId,
    email: 'user@example.com',
    firstName: 'Test',
    lastName: 'User',
    isActive: true,
    isVerified: true,
    isGuest: false,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );

  /// The Money timeline with the saved expense on it (under its temp id,
  /// as the list shows it until its create syncs), and the receipt sheet
  /// pushed over it.
  Future<void> openReceiptSheet(
    WidgetTester tester, {
    required _Finance finance,
    required _Attachments attachments,
    required _Server server,
    required _Pops pops,
  }) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final expense = ExpenseDisplay(
      id: _localId,
      description: 'Weekly shop',
      amount: 12,
      baseAmount: 12,
      fxRate: 1,
      baseCurrency: 'USD',
      payer: 'You',
      currency: 'USD',
      category: 'groceries',
      date: DateTime(2026, 1, 2),
      createdAt: DateTime(2026, 1, 2),
    );
    final scroll = ScrollController();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        authStateProvider.overrideWith((ref) => true),
        cachedGroupsProvider.overrideWith((ref) async => [group]),
        groupServiceProviderAsync.overrideWith((ref) async => FakeGroupService(
              groups: [group],
              members: const [
                GroupMemberProfile(
                    userId: _userId, displayName: 'Test User', role: 'owner'),
              ],
            )),
        authServiceProviderAsync
            .overrideWith((ref) async => FakeAuthService(currentUser: user)),
        financeRepositoryProvider.overrideWith((ref) async => finance),
        financeServiceProviderAsync.overrideWith((ref) async => server),
        attachmentRepositoryProvider.overrideWith((ref) async => attachments),
        connectivityServiceProvider
            .overrideWithValue(fakes.FakeConnectivityService()),
      ],
      child: MaterialApp(
        navigatorObservers: [pops],
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: ExpenseTimelineBody(
              groups: [
                ExpenseGroupDisplay(
                  label: 'Today',
                  date: DateTime(2026, 1, 2),
                  expenses: [expense],
                ),
              ],
              controller: scroll,
              isLoadingMore: false,
              hasPageError: false,
              onLoadMore: () {},
              onRefresh: () async {},
              onAddExpense: () {},
              onOpenExpense: (_) {},
            ),
            floatingActionButton: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: SingleChildScrollView(
                      child: ExpenseCreationSheet(receiptImage: _Receipt()),
                    ),
                  ),
                ),
              ),
              child: const Text('Scan receipt'),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.tap(find.text('Scan receipt'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '12.00');
    await tester.enterText(fields.at(1), 'Weekly shop');
    await tester.pump();
    await tester.ensureVisible(find.text('Add expense'));
    await tester.pump();
  }

  testWidgets('a receipt save closes the sheet before the receipt uploads',
      (tester) async {
    final finance = _Finance();
    final attachments = _Attachments();
    final server = _Server();
    final pops = _Pops();
    await openReceiptSheet(tester,
        finance: finance, attachments: attachments, server: server, pops: pops);

    await tester.tap(find.text('Add expense'));
    final closedAfter = await pumpUntil(tester, () => pops.count > 0);
    // ignore: avoid_print
    print('P2 receipt save: sheet closed after $closedAfter ms '
        '(simulated sync ${_syncLatency.inMilliseconds} + upload '
        '${_uploadLatency.inMilliseconds} + attach '
        '${_attachLatency.inMilliseconds} ms)');
    expect(closedAfter, lessThan(100),
        reason: 'the sheet waits for nothing past the local write');

    // The upload carries on behind the closed sheet, shown on the row.
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Uploading receipt…'), findsOneWidget);
    await pumpUntil(tester, () => server.attached.isNotEmpty);
    expect(server.attached, [(_serverId, 'attachment-1')]);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Uploading receipt…'), findsNothing);
  });

  testWidgets('a receipt that fails to upload shows on its row and retries',
      (tester) async {
    final finance = _Finance();
    final attachments = _Attachments()..failuresLeft = 1;
    final server = _Server();
    final pops = _Pops();
    await openReceiptSheet(tester,
        finance: finance, attachments: attachments, server: server, pops: pops);

    await tester.tap(find.text('Add expense'));
    await pumpUntil(tester, () => pops.count > 0);
    await pumpUntil(
        tester, () => find.text("Receipt didn't upload").evaluate().isNotEmpty);
    expect(server.attached, isEmpty);

    await tester.tap(find.text('Retry'));
    await pumpUntil(tester, () => server.attached.isNotEmpty);
    expect(server.attached, [(_serverId, 'attachment-1')]);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text("Receipt didn't upload"), findsNothing);
  });
}
