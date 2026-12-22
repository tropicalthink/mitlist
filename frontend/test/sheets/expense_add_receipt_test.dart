// A receipt can be added to an expense that was typed, not scanned: the
// expense used to say "add one when editing", where there was no way to.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart' hide Split;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/attachment_models.dart';
import 'package:mitlist/models/expense_receipt_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/providers/attachment_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/repositories/attachment_repository.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/services/finance_service.dart';
import 'package:mitlist/sheets/expense_detail_sheet.dart';
import 'package:mitlist/widgets/attachment_image.dart';
import 'package:mitlist/widgets/pending_photo_tile.dart';

const _group = '11111111-1111-1111-1111-111111111111';
const _expense = '22222222-2222-2222-2222-222222222222';
final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

class _Finance implements FinanceRepository, FinanceService {
  final attached = <String>[];

  @override
  String resolveId(String id) => id;
  @override
  Future<String?> syncExpenseNow(String expenseId) async => expenseId;
  @override
  Future<List<Split>> loadExpenseSplits(String expenseId) async => const [];
  @override
  Future<List<ExpenseReceipt>> loadExpenseReceipts(
          {required String groupId, required String expenseId}) async =>
      [
        for (final id in attached)
          ExpenseReceipt.fromJson({
            'attachment_id': id,
            'expense_id': expenseId,
            'group_id': groupId,
            'url': 'https://files.test/$id',
            'filename': 'receipt.png',
            'content_type': 'image/png',
            'created_at': '2026-12-22T10:00:00Z',
          }),
      ];
  @override
  Future<void> attachExpenseReceipt(
          {required String groupId,
          required String expenseId,
          required String attachmentId}) async =>
      attached.add(attachmentId);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Attachments implements AttachmentRepository {
  final upload = Completer<Attachment>();
  @override
  Future<Attachment> uploadAttachment({
    required String groupId,
    required String purpose,
    required String filename,
    required String contentType,
    required Uint8List bytes,
  }) =>
      upload.future;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('a picked photo shows at once and stays once it is attached',
      (tester) async {
    final finance = _Finance();
    final attachments = _Attachments();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        financeRepositoryProvider.overrideWith((ref) async => finance),
        financeServiceProviderAsync.overrideWith((ref) async => finance),
        attachmentRepositoryProvider.overrideWith((ref) async => attachments),
      ],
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
              onEdit: () {},
              pickReceipt: () async => XFile.fromData(_png,
                  name: 'receipt.png', mimeType: 'image/png'),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add a receipt photo'));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.byType(PendingPhotoTile), findsOneWidget);

    attachments.upload.complete(Attachment.fromJson({
      'id': 'a1',
      'group_id': _group,
      'user_id': 'me',
      'purpose': 'expense_receipt',
      'object_key': 'groups/a1/receipt.png',
      'content_type': 'image/png',
      'created_at': '2026-12-22T10:00:00Z',
    }));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.pump();
    expect(finance.attached, ['a1']);
    expect(find.byType(PendingPhotoTile), findsNothing);
    expect(find.byType(AttachmentImage), findsOneWidget);
  });
}
