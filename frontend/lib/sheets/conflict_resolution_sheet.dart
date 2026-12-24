import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../providers/finance_provider.dart';
import '../providers/group_provider.dart';
import '../providers/list_provider.dart';
import '../l10n/app_localizations.dart';
import '../providers/outbox_provider.dart';
import '../storage/app_database.dart';
import '../theme/spacing.dart';
import '../utils/expense_categories.dart';
import '../utils/format_currency.dart';
import '../utils/list_item_edit.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';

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
    // The last one settled: there is nothing left to ask.
    ref.listen(conflictsProvider, (before, now) {
      if ((before?.valueOrNull?.isNotEmpty ?? false) &&
          (now.valueOrNull?.isEmpty ?? false) &&
          (ModalRoute.of(context)?.isCurrent ?? false)) {
        Navigator.of(context).pop();
      }
    });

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
          Text(
            l10n.sheetConflictDescription,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          for (final (i, conflict) in conflicts.indexed) ...[
            if (i > 0) const Divider(height: MitlistSpacing.lg),
            _ConflictChoice(key: ValueKey(conflict.id), conflict: conflict),
          ],
        ],
      ),
    );
  }
}

/// One thing changed twice: both versions, each with its own Keep. Only what
/// this person changed is compared; the rest is the same either way.
class _ConflictChoice extends ConsumerWidget {
  final Conflict conflict;
  const _ConflictChoice({super.key, required this.conflict});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final local = _patchFields(conflict.localPayloadJson);
    final server = _fields(conflict.serverPayloadJson);
    final changed = {for (final key in local.keys) _snake(key)};
    final String mine;
    final String theirs;
    if (conflict.entityType == 'updateExpense') {
      final currency = server['currency'] as String?;
      mine = _summarizeExpense(l10n, local, changed, currency);
      theirs = _summarizeExpense(l10n, server, changed, currency);
    } else {
      final listId =
          server['list_id'] ?? _fields(conflict.localPayloadJson)['listId'];
      final currency = listId is String
          ? ref.watch(_listCurrencyProvider(listId)).valueOrNull
          : null;
      mine = _summarizeItem(l10n, local, changed, currency);
      theirs = _summarizeItem(l10n, server, changed, currency);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: MitlistSpacing.md),
        Text(_title(l10n, conflict), style: theme.textTheme.titleSmall),
        _version(
          context,
          label: l10n.sheetConflictLocal,
          value: mine,
          keep: l10n.sheetConflictKeepLocal,
          onKeep: () => _resolve(ref, keepLocal: true),
        ),
        _version(
          context,
          label: l10n.sheetConflictServer,
          value: theirs,
          keep: l10n.sheetConflictKeepServer,
          onKeep: () => _resolve(ref, keepLocal: false),
        ),
      ],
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

  Widget _version(
    BuildContext context, {
    required String label,
    required String value,
    required String keep,
    required VoidCallback onKeep,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: MitlistSpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                Text(value, style: theme.textTheme.bodyLarge),
              ],
            ),
          ),
          const SizedBox(width: MitlistSpacing.md),
          AppButton(
            text: AppLocalizations.of(context)!.sheetConflictKeep,
            semanticLabel: '$keep: $value',
            variant: AppButtonVariant.outline,
            onPressed: onKeep,
          ),
        ],
      ),
    );
  }

  /// What it was called when this person began editing, else what it is now.
  static String _title(AppLocalizations l10n, Conflict c) {
    final base = _fields(c.localPayloadJson)['base'];
    final fields = {
      ..._fields(c.serverPayloadJson),
      if (base is Map) ...base.cast<String, dynamic>(),
    };
    if (c.entityType == 'updateExpense') {
      final desc = fields['description'];
      return desc is String && desc.isNotEmpty
          ? desc
          : l10n.sheetConflictExpenseChanged;
    }
    final name = fields['name'];
    return name is String && name.isNotEmpty
        ? name
        : l10n.sheetConflictItemChanged;
  }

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

  /// [fields]' value of the snake_case [key], also read under its camelCase
  /// name (how some queued payloads spell it).
  static Object? _field(Map<String, dynamic> fields, String key) =>
      fields[key] ?? fields[_camel(key)];

  /// The [changed] fields among [all], with those that only read together.
  static Map<String, dynamic> _only(
      Map<String, dynamic> all, Set<String> changed) {
    final keep = {
      ...changed,
      if (changed.contains('quantity') || changed.contains('unit')) ...[
        'quantity',
        'unit',
      ],
      if (changed.contains('amount')) 'currency',
    };
    return {
      for (final e in all.entries)
        if (keep.contains(_snake(e.key))) e.key: e.value,
    };
  }

  /// A version of a list item as its line shows it: "Oat milk" when only the
  /// name was changed, else "Amount: 2 l, Price: €2.50, Bought".
  static String _summarizeItem(AppLocalizations l10n, Map<String, dynamic> all,
      Set<String> changed, String? currency) {
    final fields = _only(all, changed);
    final only = _field(fields, 'name');
    if (fields.length == 1 && only is String && only.isNotEmpty) return only;
    final parts = <String>[];
    void add(String label, String value) =>
        parts.add(l10n.sheetConflictField(label, value));
    final name = _field(fields, 'name');
    if (name is String && name.isNotEmpty) add(l10n.commonName, name);
    final quantity = _field(fields, 'quantity');
    final unit = _field(fields, 'unit');
    if (quantity is num) {
      final amount = formatItemAmount(quantity.toDouble());
      add(l10n.listItemQuantityAmount,
          unit is String && unit.isNotEmpty ? '$amount $unit' : '$amount×');
    } else if (unit is String && unit.isNotEmpty) {
      add(l10n.listItemUnit, unit);
    }
    final note = _field(fields, 'note');
    if (note is String && note.isNotEmpty) {
      add(l10n.listItemNoteLabel, note);
    } else if (changed.contains('note')) {
      add(l10n.listItemNoteLabel, '–');
    }
    final price = _field(fields, 'price_cents');
    if (price is num) {
      add(l10n.listDetailPriceInput, _money(l10n, price.toInt(), currency));
    } else if (changed.contains('price_cents')) {
      add(l10n.listDetailPriceInput, '–');
    }
    final checked = _field(fields, 'checked');
    if (checked is bool) {
      parts.add(
          checked ? l10n.sheetConflictBought : l10n.sheetConflictNotBought);
    }
    return parts.isEmpty ? l10n.sheetConflictNothingShown : parts.join(', ');
  }

  /// A version of an expense: "Amount: €12.00, Category: Groceries, ...".
  static String _summarizeExpense(AppLocalizations l10n,
      Map<String, dynamic> all, Set<String> changed, String? serverCurrency) {
    final fields = _only(all, changed);
    final only = _field(fields, 'description');
    if (fields.length == 1 && only is String && only.isNotEmpty) return only;
    final parts = <String>[];
    void add(String label, String value) =>
        parts.add(l10n.sheetConflictField(label, value));
    final description = _field(fields, 'description');
    if (description is String && description.isNotEmpty) {
      add(l10n.commonDescription, description);
    }
    final currency = _field(fields, 'currency');
    final amount = _field(fields, 'amount');
    if (amount is num) {
      add(
          l10n.expenseCreationSplitValuesAmount,
          _money(l10n, amount.toInt(),
              currency is String ? currency : serverCurrency));
    } else if (currency is String && currency.isNotEmpty) {
      add(l10n.currencyDropdownLabel, currency);
    }
    final category = _field(fields, 'category');
    if (category is String && category.isNotEmpty) {
      add(l10n.expenseCreationCategoryLabel,
          expenseCategoryLabel(l10n, category));
    }
    final notes = _field(fields, 'notes');
    if (notes is String && notes.isNotEmpty) {
      add(l10n.listItemNoteLabel, notes);
    } else if (changed.contains('notes')) {
      add(l10n.listItemNoteLabel, '–');
    }
    final date = DateTime.tryParse('${_field(fields, 'date') ?? ''}');
    if (date != null) {
      add(l10n.expenseCreationDatePrefix,
          DateFormat.yMMMd(l10n.localeName).format(date.toLocal()));
    }
    return parts.isEmpty ? l10n.sheetConflictNothingShown : parts.join(', ');
  }

  /// [cents] in [currency], or as a plain amount when the household's
  /// currency is not known here.
  static String _money(AppLocalizations l10n, int cents, String? currency) =>
      currency == null || currency.isEmpty
          ? NumberFormat.decimalPatternDigits(
                  locale: l10n.localeName, decimalDigits: 2)
              .format(cents / 100)
          : formatCurrency(cents, currency, locale: l10n.localeName);

  static String _snake(String camel) =>
      camel.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]!.toLowerCase()}');

  static String _camel(String snake) {
    final parts = snake.split('_');
    return parts.first +
        parts.skip(1).map((p) => p[0].toUpperCase() + p.substring(1)).join();
  }
}

/// The currency of the household [listId] belongs to, when this device has
/// the list and the household cached.
final _listCurrencyProvider =
    FutureProvider.autoDispose.family<String?, String>((ref, listId) async {
  final db = ref.watch(appDatabaseProvider);
  final list = await (db.select(db.listsTable)
        ..where((t) => t.id.equals(listId)))
      .getSingleOrNull();
  if (list == null) return null;
  final groups = await ref.watch(cachedGroupsProvider.future);
  return groups.where((g) => g.id == list.groupId).firstOrNull?.currency;
});
