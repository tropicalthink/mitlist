import 'dart:async';

import 'package:flutter/material.dart' hide Split;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../models/expense_receipt_models.dart';
import '../models/finance_models.dart';
import '../providers/attachment_provider.dart';
import '../providers/finance_provider.dart';
import '../repositories/outbox_error_classifier.dart';
import '../services/background_uploads.dart';
import '../services/expense_receipt_upload.dart';
import '../services/response_cache_interceptor.dart';
import '../theme/spacing.dart';
import '../theme/typography.dart';
import '../utils/format_currency.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/app_card.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_divider.dart';
import '../widgets/app_icon.dart';
import '../l10n/app_localizations.dart';

import '../widgets/app_toast.dart';
import '../widgets/attachment_image.dart';
import '../widgets/money_text.dart';
import '../widgets/pending_photo_tile.dart';

class ExpenseDetailSheet extends ConsumerStatefulWidget {
  const ExpenseDetailSheet({
    super.key,
    required this.groupId,
    required this.expenseId,
    required this.description,
    required this.amountLabel,
    this.convertedLabel,
    required this.payer,
    this.payerIsMe = false,
    required this.date,
    this.notes = '',
    this.onDelete,
    this.onEdit,
    this.currency = 'USD',
    this.baseCurrency,
    this.userLabels = const {},
    this.pickReceipt,
  });

  /// Picks a receipt's photo; the device's gallery when not given.
  final Future<XFile?> Function()? pickReceipt;

  final String groupId;
  final String expenseId;
  final String description;
  final String amountLabel;

  /// Optional "≈ converted" label shown under [amountLabel] when the expense
  /// was recorded in a non-base currency. Null when no conversion applies.
  final String? convertedLabel;
  final String payer;
  final bool payerIsMe;

  /// The day it was paid.
  final DateTime date;

  /// What was written with it: a receipt's lines, a remark.
  final String notes;
  final VoidCallback? onDelete;

  /// Opens the expense in the edit form (the caller closes this sheet first).
  final VoidCallback? onEdit;
  final String currency;

  /// The household base currency. Splits are denominated in it; falls back to
  /// [currency] when not provided.
  final String? baseCurrency;
  final Map<String, String> userLabels;

  static Future<void> show(
    BuildContext context, {
    required String groupId,
    required String expenseId,
    required String description,
    required String amountLabel,
    String? convertedLabel,
    required String payer,
    bool payerIsMe = false,
    required DateTime date,
    String notes = '',
    VoidCallback? onDelete,
    VoidCallback? onEdit,
    String currency = 'USD',
    String? baseCurrency,
    Map<String, String> userLabels = const {},
  }) async {
    final l10n = AppLocalizations.of(context)!;
    return showAppBottomSheet(
      context: context,
      title: l10n.sheetExpenseDetailTitle,
      body: ExpenseDetailSheet(
        groupId: groupId,
        expenseId: expenseId,
        description: description,
        amountLabel: amountLabel,
        convertedLabel: convertedLabel,
        payer: payer,
        payerIsMe: payerIsMe,
        date: date,
        notes: notes,
        onDelete: onDelete,
        onEdit: onEdit,
        currency: currency,
        baseCurrency: baseCurrency,
        userLabels: userLabels,
      ),
    );
  }

  @override
  ConsumerState<ExpenseDetailSheet> createState() => _ExpenseDetailSheetState();
}

class _ExpenseDetailSheetState extends ConsumerState<ExpenseDetailSheet> {
  bool _removing = false;
  bool _isDeleting = false;
  List<ExpenseReceipt> _receipts = const [];

  /// Photos that just landed, drawn until the receipts are read again.
  List<PendingPhoto> _landed = const [];

  /// Photos still uploading, as last drawn.
  List<PendingPhoto> _sending = const [];
  List<Split> _splits = const [];
  bool _loadingSplits = true;

  /// Splits could not be fetched because the device is offline (and none
  /// were cached), as opposed to the expense genuinely having none.
  bool _splitsUnavailable = false;

  /// Set once the server's (or the outbox's) splits are on screen, so last
  /// visit's saved copy never covers them.
  bool _splitsLive = false;
  bool _receiptsLive = false;

  @override
  void initState() {
    super.initState();
    _loadReceipts(paintSaved: true);
    _loadSplits();
  }

  /// Paints the response cache's last answer for [load] while the network
  /// answers. Never goes to the network.
  void _paintSaved<T>(Future<T> Function() load, void Function(T) paint) {
    unawaited(ResponseCacheInterceptor.savedOnly(load).then((saved) {
      if (mounted) setState(() => paint(saved));
    }, onError: (Object _) {}));
  }

  /// Offline the last fetched splits are served from the response cache, and
  /// an expense still waiting to sync gets splits computed on the device.
  /// With neither, a connection failure just leaves the section out: being
  /// offline is not something to raise a toast about.
  Future<void> _loadSplits() async {
    try {
      final repo = await ref.read(financeRepositoryProvider.future);
      final live = repo.loadExpenseSplits(widget.expenseId)..ignore();
      _paintSaved(() => repo.loadExpenseSplits(widget.expenseId), (saved) {
        if (_splitsLive) return;
        _splits = saved;
        _loadingSplits = false;
      });
      final splits = await live;
      if (!mounted) return;
      _splitsLive = true;
      setState(() {
        _splits = splits;
        _loadingSplits = false;
        _splitsUnavailable = false;
      });
    } catch (e) {
      // Last visit's splits stay up when the live answer fails.
      if (mounted && _splits.isEmpty) {
        final l10n = AppLocalizations.of(context)!;
        final offline = _isOffline(e);
        setState(() {
          _loadingSplits = false;
          _splitsUnavailable = offline;
        });
        if (!offline) {
          AppToast.error(context, l10n.expenseDetailCouldNotLoadSplits);
        }
      }
    }
  }

  static bool _isOffline(Object error) =>
      classifyOutboxError(error) == OutboxErrorDisposition.unreachable;

  Future<void> _loadReceipts({bool paintSaved = false}) async {
    try {
      final repo = await ref.read(financeRepositoryProvider.future);
      Future<List<ExpenseReceipt>> load() => repo.loadExpenseReceipts(
            groupId: widget.groupId,
            expenseId: widget.expenseId,
          );
      final live = load()..ignore();
      if (paintSaved) {
        _paintSaved(load, (saved) {
          if (_receiptsLive) return;
          _receipts = saved;
        });
      }
      final receipts = await live;
      if (!mounted) return;
      _receiptsLive = true;
      setState(() {
        _receipts = receipts;
        _landed = const [];
      });
    } catch (e) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      if (!_isOffline(e)) {
        AppToast.error(context, l10n.expenseDetailCouldNotLoadReceipts);
      }
    }
  }

  /// Shows the picked photo on the expense at once; it uploads behind.
  Future<void> _addReceipt() async {
    final container = ProviderScope.containerOf(context, listen: false);
    final pick = widget.pickReceipt ??
        () => ImagePicker().pickImage(source: ImageSource.gallery);
    final file = await pick();
    if (file == null) return;
    final bytes = await file.readAsBytes();
    uploadExpenseReceipt(
      container: container,
      repo: await container.read(financeRepositoryProvider.future),
      groupId: widget.groupId,
      expenseId: widget.expenseId,
      filename: file.name,
      contentType: file.mimeType ?? '',
      bytes: bytes,
    );
  }

  Future<void> _openReceiptViewer(ExpenseReceipt receipt) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) {
        final l10nInner = AppLocalizations.of(context)!;
        return Dialog.fullscreen(
          backgroundColor:
              Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Stack(
            children: [
              Center(
                child: InteractiveViewer(
                  minScale: 0.5,
                  maxScale: 4,
                  child: AttachmentImage(
                    cacheKey: receipt.attachmentId,
                    url: receipt.url,
                    fit: BoxFit.contain,
                    cacheWidth: (MediaQuery.sizeOf(context).width *
                            MediaQuery.devicePixelRatioOf(context) *
                            1.5)
                        .round(),
                    errorBuilder: (_, __, ___) => Padding(
                      padding: const EdgeInsets.all(MitlistSpacing.lg),
                      child: Text(
                        l10nInner.expenseDetailFailedLoadReceipt,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.onSurface),
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: IconButton(
                    tooltip: l10nInner.commonClose,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: AppIcon(
                        name: 'xMark',
                        color: Theme.of(context).colorScheme.onSurface),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _removeReceipt(ExpenseReceipt receipt) async {
    if (_removing) return;
    setState(() {
      _removing = true;
    });

    try {
      final finance = await ref.read(financeServiceProviderAsync.future);
      await finance.detachExpenseReceipt(
        groupId: widget.groupId,
        expenseId: widget.expenseId,
        attachmentId: receipt.attachmentId,
      );

      // Best-effort: also delete the underlying attachment to avoid orphans.
      try {
        final attSvc = await ref.read(attachmentServiceProviderAsync.future);
        await attSvc.deleteAttachment(
          groupId: widget.groupId,
          attachmentId: receipt.attachmentId,
        );
      } catch (_) {
        // Best-effort attachment cleanup; silently ignore failures.
      }

      if (!mounted) return;
      setState(() => _removing = false);
      await _loadReceipts();
    } catch (e) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      setState(() {
        _removing = false;
      });
      // Receipt changes are online-only (the attachment lives in storage).
      AppToast.error(
          context,
          _isOffline(e)
              ? l10n.commonCheckConnection
              : l10n.expenseDetailCouldNotRemoveReceipt);
    }
  }

  Future<void> _showReceiptActions(ExpenseReceipt receipt) async {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    final action = await showAppBottomSheet<String>(
      context: context,
      title: l10n.expenseDetailReceipt,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const AppIcon(name: 'openInFull'),
            title: Text(l10n.expenseDetailView),
            onTap: () => Navigator.of(context).pop('view'),
          ),
          ListTile(
            leading: const AppIcon(name: 'minusCircleOutline'),
            title: Text(
                _removing ? l10n.expenseDetailRemoving : l10n.commonRemove),
            onTap: _removing ? null : () => Navigator.of(context).pop('remove'),
          ),
          const SizedBox(height: MitlistSpacing.sm),
        ],
      ),
    );

    if (action == 'view') {
      await _openReceiptViewer(receipt);
    } else if (action == 'remove') {
      await _removeReceipt(receipt);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final quietStyle = textTheme.bodyMedium?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );

    final uploads = ref.watch(backgroundUploadsProvider);
    _sending = uploads.of(widget.expenseId);
    final sending = [..._landed, ..._sending];
    ref.listen(
        backgroundUploadsProvider.select((u) => u.of(widget.expenseId).length),
        (before, now) {
      if (before == null || now >= before) return;
      final left = uploads.of(widget.expenseId);
      _landed = [
        ..._landed,
        for (final photo in _sending)
          if (!left.contains(photo)) photo
      ];
      unawaited(_loadReceipts());
    });

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.description,
          style: textTheme.titleLarge,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: MitlistSpacing.xs),
        // The amount is what the sheet is about: the largest thing on it.
        MoneyText(
          widget.amountLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: MitlistTypography.money(
            color: Theme.of(context).colorScheme.onSurface,
          ).copyWith(
            fontSize: textTheme.headlineMedium?.fontSize,
            height: textTheme.headlineMedium?.height,
          ),
        ),
        if (widget.convertedLabel != null) ...[
          const SizedBox(height: MitlistSpacing.xs),
          Text(
            '≈ ${widget.convertedLabel}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: MitlistSpacing.xs),
        Text(
          [
            widget.payerIsMe
                ? l10n.expenseRowYouPaid
                : l10n.expensePaidBy(widget.payer),
            DateFormat.MMMEd(Localizations.localeOf(context).toString())
                .format(widget.date.toLocal()),
          ].join(' · '),
          style: quietStyle,
        ),
        if (widget.notes.trim().isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.sm),
          Text(
            widget.notes.trim(),
            maxLines: 12,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodyMedium,
          ),
        ],
        const SizedBox(height: MitlistSpacing.md),
        if (!_loadingSplits && _splits.isNotEmpty) ...[
          Text(l10n.sheetExpenseDetailSplits,
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: MitlistSpacing.sm),
          AppCard(
            variant: AppCardVariant.outlined,
            padding: AppCardPadding.md,
            child: Column(
              children: [
                for (var i = 0; i < _splits.length; i++) ...[
                  if (i > 0) const AppDivider(),
                  _SplitRow(
                      split: _splits[i],
                      currency: widget.baseCurrency ?? widget.currency,
                      userLabels: widget.userLabels),
                ],
              ],
            ),
          ),
          const SizedBox(height: MitlistSpacing.md),
        ],
        if (!_loadingSplits && _splits.isEmpty && !_splitsUnavailable)
          Text(l10n.expenseDetailNotSplitYet, style: quietStyle),
        if (_receipts.isNotEmpty || sending.isNotEmpty) ...[
          SizedBox(
            height: 84,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemBuilder: (context, i) {
                if (i >= _receipts.length) {
                  final photo = sending[i - _receipts.length];
                  return AspectRatio(
                    aspectRatio: 1,
                    child: PendingPhotoTile(
                      photo: photo,
                      onRetry: () => uploads.retry(photo),
                      cacheWidth:
                          (84 * MediaQuery.devicePixelRatioOf(context) * 1.5)
                              .round(),
                    ),
                  );
                }
                final r = _receipts[i];
                return GestureDetector(
                  onTap: () => _openReceiptViewer(r),
                  onLongPress: () => _showReceiptActions(r),
                  child: Semantics(
                    button: true,
                    label: l10n.expenseDetailView,
                    child: ClipRRect(
                      borderRadius: BorderRadius.zero,
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            AttachmentImage(
                              cacheKey: r.attachmentId,
                              url: r.url,
                              fit: BoxFit.cover,
                              cacheWidth: (84 *
                                      MediaQuery.devicePixelRatioOf(context) *
                                      1.5)
                                  .round(),
                              errorBuilder: (_, __, ___) => Container(
                                color: Theme.of(context)
                                    .colorScheme
                                    .surfaceContainerLow,
                                alignment: Alignment.center,
                                child:
                                    const AppIcon(name: 'receiptLongOutline'),
                              ),
                            ),
                            if (_removing)
                              const Align(
                                alignment: Alignment.bottomCenter,
                                child: LinearProgressIndicator(minHeight: 2),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
              separatorBuilder: (_, __) =>
                  const SizedBox(width: MitlistSpacing.sm),
              itemCount: _receipts.length + sending.length,
            ),
          ),
          const SizedBox(height: MitlistSpacing.sm),
        ],
        // Whoever may edit the expense may add its receipt, also when it was
        // not scanned (a browser cannot scan).
        if (widget.onEdit != null)
          AppButton(
            variant: AppButtonVariant.ghost,
            icon: const AppIcon(name: 'camera'),
            text: l10n.expenseDetailAddReceipt,
            onPressed: _isDeleting ? null : _addReceipt,
          ),
        if (widget.onEdit != null) ...[
          const SizedBox(height: MitlistSpacing.md),
          SizedBox(
            width: double.infinity,
            child: AppButton(
              variant: AppButtonVariant.outline,
              size: AppButtonSize.lg,
              icon: const AppIcon(name: 'pencil'),
              text: l10n.expenseEditAction,
              onPressed: _isDeleting ? null : widget.onEdit,
            ),
          ),
        ],
        if (widget.onDelete != null) ...[
          const SizedBox(height: MitlistSpacing.lg),
          const AppDivider(),
          const SizedBox(height: MitlistSpacing.sm),
          SizedBox(
            width: double.infinity,
            child: AppButton(
              variant: AppButtonVariant.ghost,
              color: AppButtonColor.error,
              size: AppButtonSize.lg,
              text: _isDeleting ? l10n.commonDeleting : l10n.expenseDeleteTitle,
              isLoading: _isDeleting,
              onPressed: _isDeleting
                  ? null
                  : () async {
                      final confirmed = await showAppDialog<bool>(
                        context: context,
                        title: l10n.expenseDeleteTitle,
                        body: Text(l10n.expenseDeleteBody),
                        actions: [
                          AppButton(
                            text: l10n.commonCancel,
                            variant: AppButtonVariant.outline,
                            onPressed: () =>
                                Navigator.of(context, rootNavigator: true)
                                    .pop(false),
                          ),
                          AppButton(
                            text: l10n.commonDelete,
                            color: AppButtonColor.error,
                            onPressed: () =>
                                Navigator.of(context, rootNavigator: true)
                                    .pop(true),
                          ),
                        ],
                      );
                      if (confirmed == true && mounted) {
                        setState(() => _isDeleting = true);
                        widget.onDelete?.call();
                      }
                    },
            ),
          ),
        ],
      ],
    );
  }
}

class _SplitRow extends StatelessWidget {
  const _SplitRow(
      {required this.split,
      required this.currency,
      this.userLabels = const {}});

  final Split split;
  final String currency;
  final Map<String, String> userLabels;

  @override
  Widget build(BuildContext context) {
    final label = userLabels[split.userId] ?? split.userId;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium),
          ),
          if (split.isSettled)
            Padding(
              padding: const EdgeInsets.only(right: MitlistSpacing.sm),
              child: AppIcon(
                name: 'checkCircle',
                size: 16,
                color: Theme.of(context).colorScheme.tertiary,
              ),
            ),
          MoneyText(
            formatCurrency(split.amount < 0 ? 0 : split.amount, currency),
            style: MitlistTypography.money(
                color: Theme.of(context).colorScheme.onSurface),
          ),
        ],
      ),
    );
  }
}
