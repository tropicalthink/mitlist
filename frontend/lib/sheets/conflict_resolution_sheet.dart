import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../providers/finance_provider.dart';
import '../providers/list_provider.dart';
import '../l10n/app_localizations.dart';
import '../providers/outbox_provider.dart';
import '../storage/app_database.dart';
import '../theme/spacing.dart';
import '../utils/format_currency.dart';
import '../utils/format_number.dart';
import '../utils/list_item_edit.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/app_card.dart';

/// Shows unresolved edit conflicts (someone else changed an item while your
/// change was queued). Per conflict: keep your version or use theirs.
Future<void> showConflictResolutionSheet(BuildContext context) {
  final l10n = AppLocalizations.of(context)!;
  return showAppBottomSheet(
    context: context,
    title: l10n.sheetConflictTitle,
    body: const _ConflictBody(),
  );
}

class _ConflictBody extends ConsumerWidget {
  const _ConflictBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final conflicts = ref.watch(conflictsProvider).valueOrNull ?? const [];

    if (conflicts.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(MitlistSpacing.lg),
        child: Text(
          l10n.sheetConflictNone,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(MitlistSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
            child: Text(
              l10n.sheetConflictDescription,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          ...conflicts.map((c) => Padding(
                padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
                child: _ConflictCard(conflict: c),
              )),
        ],
      ),
    );
  }
}

class _ConflictCard extends ConsumerWidget {
  final Conflict conflict;
  const _ConflictCard({required this.conflict});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final keys =
        conflict.entityType == 'updateExpense' ? _expenseKeys : _itemKeys;
    final mine =
        _summarize(l10n, _patchFields(conflict.localPayloadJson), keys);
    final theirs = _summarize(l10n, _fields(conflict.serverPayloadJson), keys);

    return AppCard(
      variant: AppCardVariant.soft,
      tint: AppCardTint.warning,
      padding: AppCardPadding.md,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_title(l10n, conflict), style: theme.textTheme.bodyMedium),
          const SizedBox(height: MitlistSpacing.sm),
          _versionRow(context, l10n.sheetConflictLocal, mine),
          const SizedBox(height: MitlistSpacing.xs),
          _versionRow(context, l10n.sheetConflictServer, theirs),
          const SizedBox(height: MitlistSpacing.sm),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  text: l10n.sheetConflictKeepLocal,
                  size: AppButtonSize.sm,
                  variant: AppButtonVariant.outline,
                  onPressed: () => _resolve(ref, keepLocal: true),
                ),
              ),
              const SizedBox(width: MitlistSpacing.sm),
              Expanded(
                child: AppButton(
                  text: l10n.sheetConflictKeepServer,
                  size: AppButtonSize.sm,
                  variant: AppButtonVariant.soft,
                  onPressed: () => _resolve(ref, keepLocal: false),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Conflicts are keyed by the op type that produced them, so the owning
  /// repository is chosen from that rather than assumed to be lists.
  Future<void> _resolve(WidgetRef ref, {required bool keepLocal}) async {
    switch (conflict.entityType) {
      case 'updateExpense':
        final repo = await ref.read(financeRepositoryProvider.future);
        await (keepLocal
            ? repo.resolveConflictKeepLocal(conflict)
            : repo.resolveConflictAcceptServer(conflict));
      default:
        final repo = await ref.read(listRepositoryProvider.future);
        await (keepLocal
            ? repo.resolveConflictKeepLocal(conflict)
            : repo.resolveConflictAcceptServer(conflict));
    }
  }

  Widget _versionRow(BuildContext context, String label, String value) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 88,
          child: Text(label, style: theme.textTheme.labelSmall),
        ),
        Expanded(
          child: Text(value, style: theme.textTheme.bodySmall),
        ),
      ],
    );
  }

  static String _title(AppLocalizations l10n, Conflict c) {
    final fields = _fields(c.serverPayloadJson);
    final expense = c.entityType == 'updateExpense';
    final name = fields[expense ? 'description' : 'name'];
    if (name is String && name.isNotEmpty) return name;
    return expense
        ? l10n.sheetConflictExpenseChanged
        : l10n.sheetConflictItemChanged;
  }

  /// Fields worth showing per entity — enough to tell two versions apart
  /// without dumping the whole payload.
  static const _itemKeys = [
    'name',
    'quantity',
    'unit',
    'note',
    'checked',
    'price_cents'
  ];
  static const _expenseKeys = [
    'description',
    'amount',
    'currency',
    'category',
    'notes',
    'date'
  ];

  static Map<String, dynamic> _fields(String json) {
    try {
      return (jsonDecode(json) as Map).cast<String, dynamic>();
    } catch (_) {
      return const {};
    }
  }

  /// Local op payload nests the edit under `patch`.
  static Map<String, dynamic> _patchFields(String json) {
    final map = _fields(json);
    final patch = map['patch'];
    if (patch is Map) return patch.cast<String, dynamic>();
    return map;
  }

  /// "2 l · 3,00 · not ticked": the values themselves, written the way the
  /// reader writes them, without field names.
  static String _summarize(
      AppLocalizations l10n, Map<String, dynamic> fields, List<String> keys) {
    final parts = <String>[];
    Object? value(String k) => fields[k] ?? fields[_camel(k)];
    for (final k in keys) {
      final v = value(k);
      if (v == null || '$v'.isEmpty) continue;
      switch (k) {
        case 'quantity':
          final q = v is num ? v.toDouble() : double.tryParse('$v');
          if (q == null) continue;
          final unit = value('unit');
          parts.add(unit is String && unit.isNotEmpty
              ? '${formatItemAmount(q)} $unit'
              : formatItemAmount(q));
        case 'unit':
          continue;
        case 'checked':
          parts.add(
              v == true ? l10n.checkToggleChecked : l10n.checkToggleNotChecked);
        case 'price_cents':
          if (v is num && v > 0) {
            parts.add(formatDecimal(v / 100, minDecimals: 2, maxDecimals: 2));
          }
        case 'amount':
          final currency = value('currency');
          if (v is num) {
            parts.add(
                formatCurrency(v.round(), currency is String ? currency : ''));
          }
        case 'currency':
          continue;
        case 'date':
          final d = DateTime.tryParse('$v');
          if (d != null) parts.add(DateFormat.yMMMd().format(d.toLocal()));
        default:
          parts.add('$v');
      }
    }
    return parts.isEmpty ? '–' : parts.join(' · ');
  }

  static String _camel(String snake) {
    final parts = snake.split('_');
    return parts.first +
        parts.skip(1).map((p) => p[0].toUpperCase() + p.substring(1)).join();
  }
}
