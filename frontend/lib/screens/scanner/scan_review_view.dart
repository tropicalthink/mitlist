import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../models/list_models.dart';
import '../../providers/grocery_provider.dart';
import '../../providers/list_provider.dart';
import '../../providers/store_provider.dart';
import '../../repositories/grocery_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../moments/moment.dart';
import '../../moments/moment_director.dart';
import '../../services/scan/canonical_resolver_service.dart';
import '../../services/scan/resolution/string_sim.dart' show normaliseText;
import '../../services/scan/ocr_training_data_service.dart';
import '../../services/scan/scan_models.dart';
import '../../services/scan/suggestion_service.dart';
import '../../theme/theme.dart';
import '../../utils/aisle_label.dart';
import '../../utils/friendly_error.dart';
import '../../utils/list_line_match.dart';
import '../../theme/spacing.dart';
import '../../theme/typography.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/chip.dart';
import '../../widgets/app_dropdown.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/app_input.dart';
import '../../widgets/mitlist_app_bar.dart';

import '../../widgets/app_toast.dart';
import '../../utils/silent_failure.dart';

const _uuid = Uuid();
const _newListSentinel = '__new__';

/// A single entry in the flat, reorderable list — either an aisle section
/// header or an actual prediction item.
class _FlatEntry {
  final bool isHeader;

  /// The aisle, or null for the lines the reader is unsure of.
  final String? aisleLabel;
  final GroceryPrediction? prediction;
  final int? itemIndex; // index in the owner's _items list

  const _FlatEntry.header(String? label)
      : isHeader = true,
        aisleLabel = label,
        prediction = null,
        itemIndex = null;

  const _FlatEntry.item(GroceryPrediction p, int idx)
      : isHeader = false,
        aisleLabel = null,
        prediction = p,
        itemIndex = idx;
}

class ScanReviewScreen extends ConsumerStatefulWidget {
  final GroceryScanResult scanResult;
  final String groupId;
  final String userId;
  final String? targetListId;
  final String? targetListName;

  const ScanReviewScreen({
    super.key,
    required this.scanResult,
    required this.groupId,
    required this.userId,
    this.targetListId,
    this.targetListName,
  });

  @override
  ConsumerState<ScanReviewScreen> createState() => _ScanReviewScreenState();
}

class _ScanReviewScreenState extends ConsumerState<ScanReviewScreen> {
  final OcrTrainingDataService _ocrTrainingData = OcrTrainingDataService();
  late List<GroceryPrediction> _items;
  late List<GroceryPrediction> _ignored;

  /// Lines the person took out here, unlike those the scan left out itself.
  final Set<String> _removed = {};
  bool _isAdding = false;

  /// Lines the scan was unsure of. They stand together on top and stay there
  /// once looked at, so nothing moves under the finger.
  late final Set<String> _unsure;

  /// Where the sure lines went, when unsure ones were left to look at.
  String? _addedTo;

  /// What went on it so far, and what was there already, as the list spells it.
  int _added = 0;
  final List<String> _alreadyOnList = [];

  static bool _isOpen(GroceryPrediction p) =>
      p.confidenceLevel != ConfidenceLevel.autoAccept && !p.userConfirmed;

  void _unsureFirst() {
    _items = [
      ..._items.where((p) => _unsure.contains(p.id)),
      ..._items.where((p) => !_unsure.contains(p.id)),
    ];
  }

  bool _ocrTrainingCaptureEnabled = false;

  // Phase 5: store picker
  String? _activeStoreId;

  // Phase 6: suggestions
  List<GrocerySuggestion> _suggestions = [];

  @override
  void initState() {
    super.initState();
    _items = List.of(widget.scanResult.items);
    _unsure = {
      for (final p in _items)
        if (_isOpen(p)) p.id,
    };
    _unsureFirst();
    _ignored = List.of(widget.scanResult.ignored);
    _activeStoreId = ref.read(selectedStoreIdProvider);
    if (_activeStoreId != null) unawaited(_refreshAisles(_activeStoreId!));
    _loadSuggestions();
    unawaited(_loadOcrTrainingCapture());
  }

  Future<void> _loadOcrTrainingCapture() async {
    final enabled = await _ocrTrainingData.isEnabled(widget.userId);
    if (mounted) setState(() => _ocrTrainingCaptureEnabled = enabled);
  }

  // ---------------------------------------------------------------------------
  // Phase 5: store picker + aisle refresh
  // ---------------------------------------------------------------------------

  Future<void> _refreshAisles(String storeId) async {
    final db = ref.read(appDatabaseProvider);
    final globalAisles = await db.getStoreAisles(
      groupId: '__global__',
      storeId: storeId,
    );
    final householdAisles = await db.getStoreAisles(
      groupId: widget.groupId,
      storeId: storeId,
    );
    if (!mounted) return;
    final aisleMap = {
      for (final a in globalAisles) a.canonicalItemId: a,
      for (final a in householdAisles) a.canonicalItemId: a,
    };
    setState(() {
      _items = _items.map((p) {
        if (p.canonicalItemId == null) return p;
        final a = aisleMap[p.canonicalItemId];
        if (a == null) return p;
        return p.copyWith(aisle: a.aisle, aisleSortOrder: a.sortOrder);
      }).toList();
      _items.sort((a, b) => a.aisleSortOrder.compareTo(b.aisleSortOrder));
      _unsureFirst();
    });
  }

  void _onStoreChanged(String? storeId) {
    if (storeId == null) return;
    setState(() => _activeStoreId = storeId);
    unawaited(ref.read(selectedStoreIdProvider.notifier).select(storeId));
    unawaited(_refreshAisles(storeId));
  }

  // ---------------------------------------------------------------------------
  // Phase 5: drag-to-reorder
  // ---------------------------------------------------------------------------

  String get _otherAisle => AppLocalizations.of(context)!.aisleOther;

  List<_FlatEntry> _buildFlatEntries() {
    String? currentAisle;
    final entries = <_FlatEntry>[];
    for (int i = 0; i < _items.length; i++) {
      final item = _items[i];
      if (_unsure.contains(item.id)) {
        if (entries.isEmpty) entries.add(const _FlatEntry.header(null));
        entries.add(_FlatEntry.item(item, i));
        continue;
      }
      final aisle = item.aisle ?? _otherAisle;
      if (aisle != currentAisle) {
        entries.add(_FlatEntry.header(aisle));
        currentAisle = aisle;
      }
      entries.add(_FlatEntry.item(item, i));
    }
    return entries;
  }

  void _onReorder(int oldFlat, int newFlat) {
    final entries = _buildFlatEntries();
    if (oldFlat >= entries.length) return;
    if (entries[oldFlat].isHeader) return; // headers aren't reorderable

    // Clamp to valid item slots (skip header destinations).
    while (newFlat < entries.length && entries[newFlat].isHeader) {
      newFlat++;
    }
    if (newFlat >= entries.length) newFlat = entries.length - 1;
    while (newFlat > 0 && entries[newFlat].isHeader) {
      newFlat--;
    }
    if (newFlat < 0 || entries[newFlat].isHeader) return;

    final srcIdx = entries[oldFlat].itemIndex!;
    final dstIdx = entries[newFlat].itemIndex!;
    if (srcIdx == dstIdx) return;
    // The unsure lines have no aisle to be moved in or out of.
    if (_unsure.contains(_items[srcIdx].id) ||
        _unsure.contains(_items[dstIdx].id)) {
      return;
    }

    setState(() {
      final moved = _items.removeAt(srcIdx);
      // Determine new aisle from surrounding items.
      final newAisle = _aisleForInsertionPoint(dstIdx, entries, newFlat);
      final reinserted = moved.copyWith(aisle: newAisle);
      _items.insert(dstIdx, reinserted);
      _renumberSortOrders();
    });
    unawaited(_uploadAisleFeedback());
  }

  /// Infers the aisle name for the position around [flatIdx] in [entries].
  String _aisleForInsertionPoint(
      int flatIdx, List<_FlatEntry> entries, int nearFlat) {
    // Scan backwards from the flat destination for the nearest header.
    for (int i = nearFlat; i >= 0; i--) {
      if (entries[i].isHeader) return entries[i].aisleLabel!;
    }
    return _items.isNotEmpty
        ? (_items.first.aisle ?? _otherAisle)
        : _otherAisle;
  }

  void _renumberSortOrders() {
    for (int i = 0; i < _items.length; i++) {
      _items[i] = _items[i].copyWith(aisleSortOrder: (i + 1) * 10);
    }
  }

  Future<void> _uploadAisleFeedback() async {
    final storeId = _activeStoreId;
    final entries = _items
        .where((p) => p.canonicalItemId != null)
        .map((p) => AisleFeedbackEntry(
              id: _uuid.v4(),
              canonicalItemId: p.canonicalItemId!,
              storeId: storeId,
              aisle: p.aisle ?? _otherAisle,
              sortOrder: p.aisleSortOrder,
            ))
        .toList();
    await ref
        .read(learningServiceProvider)
        .aisles(groupId: widget.groupId, entries: entries);
  }

  // ---------------------------------------------------------------------------
  // Phase 6: suggestions
  // ---------------------------------------------------------------------------

  Future<void> _loadSuggestions() async {
    final db = ref.read(appDatabaseProvider);
    final presentIds =
        _items.map((p) => p.canonicalItemId).whereType<String>().toList();
    if (presentIds.isEmpty) return;
    final svc = SuggestionService(db);
    final suggestions = await svc.suggest(
      groupId: widget.groupId,
      presentCanonicalIds: presentIds,
    );
    if (mounted) setState(() => _suggestions = suggestions);
  }

  void _addSuggestion(GrocerySuggestion suggestion) {
    final newItem = GroceryPrediction(
      id: _uuid.v4(),
      rawText: suggestion.displayName,
      displayName: suggestion.displayName,
      canonicalItemId: suggestion.canonicalItemId,
      confidenceLevel: ConfidenceLevel.autoAccept,
      confidenceScore: 1.0,
    );
    setState(() {
      _items.add(newItem);
      _suggestions
          .removeWhere((s) => s.canonicalItemId == suggestion.canonicalItemId);
    });
  }

  // ---------------------------------------------------------------------------
  // Item editing
  // ---------------------------------------------------------------------------

  void _updateItem(int index, GroceryPrediction updated) {
    final prev = _items[index];
    final confirmed = updated.userConfirmed ||
        updated.canonicalItemId != prev.canonicalItemId ||
        updated.displayName != prev.displayName;
    setState(() => _items[index] = updated.copyWith(userConfirmed: confirmed));
  }

  void _removeItem(int index) {
    final item = _items[index];
    setState(() {
      _items.removeAt(index);
      _ignored.add(item);
    });
    _removed.add(item.id);
  }

  void _restoreIgnored(int index) {
    final item = _ignored[index];
    _removed.remove(item.id);
    setState(() {
      _ignored.removeAt(index);
      _items.add(item);
      _unsureFirst();
    });
  }

  /// What this review taught, learned when it is added and not before: until
  /// then every change here can still be taken back.
  Future<void> _learn(Set<String> adding) async {
    final learning = ref.read(learningServiceProvider);
    try {
      for (final (i, item) in _items.indexed) {
        if (!item.userConfirmed || !adding.contains(item.id)) continue;
        var means = item.canonicalItemId;
        if (means == null) {
          // Typed by hand over what was read.
          means = await ref
              .read(canonicalLinkServiceProvider)
              .resolveHighConfidence(item.displayName, widget.groupId);
          if (means == null) continue;
          _items[i] = item.copyWith(canonicalItemId: means);
        }
        if (item.itemName == null ||
            normaliseText(item.cleanName) == normaliseText(item.displayName)) {
          continue;
        }
        // Keyed on the cleaned name: the raw line still carries bullets and
        // quantities ("- 2 Milch") that no later lookup will ever match.
        await learning.wordMeans(
          groupId: widget.groupId,
          userId: widget.userId,
          word: item.cleanName,
          canonicalItemId: means,
        );
      }
      for (final item in _ignored) {
        final guess = item.canonicalItemId;
        // Only a guess is refused. A line that was read right and left out is
        // still what it says.
        if (guess == null ||
            item.userConfirmed ||
            item.confidenceLevel == ConfidenceLevel.autoAccept ||
            !_removed.contains(item.id)) {
          continue;
        }
        await learning.wordIsNot(
          groupId: widget.groupId,
          userId: widget.userId,
          word: item.cleanName,
          canonicalItemId: guess,
        );
      }
      _removed.clear();
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  void _acceptAll() {
    setState(() {
      _items = _items
          .map((p) => p.copyWith(confidenceLevel: ConfidenceLevel.autoAccept))
          .toList();
    });
  }

  // ---------------------------------------------------------------------------
  // Add to list
  // ---------------------------------------------------------------------------

  /// Puts the sure lines on the list. Those the scan was unsure of and nobody
  /// looked at stay here for a second look, and go on as read with the next
  /// tap: never along with the others as if they were right.
  Future<void> _addToList() async {
    final listId = _addedTo ?? await _resolveTargetListId();
    if (listId == null || !mounted) return;
    final sure = _items.where((p) => !_isOpen(p)).toList();
    final adding = sure.isEmpty ? _items.toList() : sure;
    final ids = {for (final p in adding) p.id};

    setState(() => _isAdding = true);

    final targetListId = listId;

    try {
      final repo = await ref.read(listRepositoryProvider.future);

      await _learn(ids);

      // Each word as the add line takes it typed: one already open is left
      // alone, a ticked one comes back, an amount tops up the line of its
      // unit, and a word read twice in the photo is added once. One at a
      // time: each write places its row after the ones already stored, so
      // writes run side by side would all take the same place.
      final lines = [...await repo.getItemsToMergeWith(targetListId)];
      final seen = <String>{};
      for (final p in _items.where((p) => ids.contains(p.id))) {
        if (!seen.add(normaliseText(p.listName))) continue;
        final bare = p.quantity == 1 && p.unit.isEmpty;
        final match =
            matchingLine(lines, p.listName, unit: bare ? null : p.unit);
        final ListItem written;
        if (bare && match != null) {
          if (!match.checked) {
            _alreadyOnList.add(match.name);
            continue;
          }
          final last = lines.fold<int>(
              -1, (max, line) => line.position > max ? line.position : max);
          written = await repo.updateItemOfflineFirst(
            targetListId,
            match.id,
            UpdateListItemRequest(
              checked: false,
              // Parked at the bottom, where a new line would land.
              position: match.position == last ? null : last + 1,
            ),
          );
        } else if (bare) {
          written = await repo.createItemOfflineFirst(
            targetListId,
            CreateListItemRequest(
              name: p.listName,
              quantity: p.quantity,
              unit: p.unit,
              canonicalItemId: p.listCanonicalItemId,
            ),
            addedBy: widget.userId,
          );
        } else {
          written = await repo.addItemAmountOfflineFirst(
            targetListId,
            name: match?.name ?? p.listName,
            amount: p.quantity,
            unit: p.unit,
            canonicalItemId: p.listCanonicalItemId,
            addedBy: widget.userId,
          );
        }
        lines
          ..removeWhere((line) => line.id == written.id)
          ..add(written);
        _added++;
      }

      // This is deliberately best-effort and local-only. A collector failure
      // must never prevent the user's list from being created.
      final sourceBytes = widget.scanResult.imageBytes;
      if (sourceBytes != null) {
        try {
          await _ocrTrainingData.recordReviewedLines(
            userId: widget.userId,
            imageBytes: sourceBytes,
            engine: widget.scanResult.engine,
            items: _items.where((p) => ids.contains(p.id)).toList(),
          );
        } catch (e, st) {
          reportSilentFailure(e, st);
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isAdding = false);
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
      return;
    }

    if (mounted) {
      setState(() {
        _isAdding = false;
        _addedTo = listId;
        _items.removeWhere((p) => ids.contains(p.id));
      });
      // With unsure lines left the page itself says what went on; a toast
      // would lie over the button for them.
      if (_items.isEmpty) _close();
    }
  }

  void _close() {
    final l10n = AppLocalizations.of(context)!;
    // Shown here, where every scan ends, and kept by the messenger on the
    // screen underneath. Nothing new is no silence: it says why.
    if (_added > 0) {
      // The scan is closed (plan 072): its one haptic, and the list's name
      // when the day's words allow.
      final listName = widget.targetListName;
      final play = MomentDirector.of(context)
          .play(ScanAdded(widget.targetListId ?? 'scan'));
      AppToast.success(
        context,
        play.words && listName != null
            ? l10n.momentScanAdded(_added, listName)
            : l10n.listDetailItemsAdded(_added),
        haptic: false,
      );
    } else if (_alreadyOnList.length == 1) {
      AppToast.info(
          context, l10n.listDetailItemAlreadyOnList(_alreadyOnList.single));
    } else if (_alreadyOnList.isNotEmpty) {
      AppToast.info(context, l10n.scanAllAlreadyOnList(_alreadyOnList.length));
    }
    Navigator.of(context).pop();
  }

  /// Leaving with lines of the paper on no list.
  Future<void> _confirmLeave() async {
    final l10n = AppLocalizations.of(context)!;
    final add = await showAppDialog<bool>(
      context: context,
      title: l10n.scanReviewNotAddedYet(_items.length),
      body: Text(_items.map((p) => p.listName).join(', '),
          maxLines: 6, overflow: TextOverflow.ellipsis),
      actions: [
        AppButton(
          text: l10n.scanReviewLeaveOut,
          variant: AppButtonVariant.outline,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        AppButton(
          text: l10n.scanReviewAddAsRead(_items.length),
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    if (add == null || !mounted) return;
    if (add) return _addToList();
    setState(_items.clear);
    _close();
  }

  Future<String?> _resolveTargetListId() async {
    final targetListId = widget.targetListId;
    if (targetListId != null) return targetListId;

    final picked = await _showListPicker();
    if (picked == null || !mounted) return null;
    if (picked != _newListSentinel) return picked;

    return _createTargetList();
  }

  Future<String?> _createTargetList() async {
    final l10n = AppLocalizations.of(context)!;
    final name = await showAppBottomSheet<String>(
      context: context,
      title: l10n.scanReviewNewList,
      body: const _NewListSheet(),
    );
    if (name == null || name.trim().isEmpty || !mounted) return null;

    // Local first, like every other list create: scanning works offline, so
    // filing the scan into a new list must too. The items below are queued
    // against the temporary id, which the outbox swaps for the server's.
    final repo = await ref.read(listRepositoryProvider.future);
    final created = await repo.createListOfflineFirst(
      CreateListRequest(groupId: widget.groupId, name: name.trim()),
    );
    return created.id;
  }

  Future<String?> _showListPicker() async {
    final l10n = AppLocalizations.of(context)!;
    final r = await ref.read(listRepositoryProvider.future);
    final lists = await r.getListsByGroupOnce(widget.groupId);

    if (!mounted) return null;

    return showAppBottomSheet<String>(
      context: context,
      title: l10n.scanReviewAddToWhichList,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ...lists.map((list) => ListTile(
                leading: const AppIcon(name: 'listBullet'),
                title: Text(list.name),
                onTap: () => Navigator.of(context).pop(list.id),
              )),
          const SizedBox(height: MitlistSpacing.sm),
          ListTile(
            leading: const AppIcon(name: 'plus'),
            title: Text(l10n.scanReviewNewListOption),
            onTap: () => Navigator.of(context).pop(_newListSentinel),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final storeCatalog = ref.watch(storeCatalogProvider);
    ref.listen<String?>(selectedStoreIdProvider, (previous, next) {
      if (!mounted || next == _activeStoreId) return;
      setState(() => _activeStoreId = next);
      if (next != null) unawaited(_refreshAisles(next));
    });
    final pendingCount = _items
        .where((p) => p.confidenceLevel != ConfidenceLevel.autoAccept)
        .length;
    final flatEntries = _buildFlatEntries();
    final sure = _items.where((p) => !_isOpen(p)).length;

    // The list's name goes on the button, which has the width for it; in the
    // title it was cut to "Add to Weekly ...".
    final ctaLabel = sure == 0 && _items.isNotEmpty
        ? l10n.scanReviewAddAsRead(_items.length)
        : widget.targetListId != null
            ? (widget.targetListName != null
                ? l10n.scanReviewAddItemsTo(sure, widget.targetListName!)
                : l10n.scanReviewAddItems(sure))
            : l10n.scanReviewAddItemsToList(sure);

    return PopScope(
      canPop: _addedTo == null || _items.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_isAdding) unawaited(_confirmLeave());
      },
      child: Scaffold(
        appBar: MitlistAppBar.titleText(
          l10n.scanReviewReviewItems,
          showStandardActions: false,
          leading: IconButton(
            icon: const AppIcon(name: 'arrowLeft'),
            tooltip: l10n.commonBack,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          actions: [
            if (pendingCount > 0)
              AppButton(
                text: l10n.scanReviewAcceptAll(pendingCount),
                onPressed: _acceptAll,
                variant: AppButtonVariant.ghost,
                size: AppButtonSize.sm,
              ),
          ],
        ),
        body: Column(
          children: [
            // Store picker (Phase 5)
            storeCatalog.maybeWhen(
              data: (stores) {
                if (stores.isEmpty) return const SizedBox.shrink();
                final selectedId = stores.any((s) => s.id == _activeStoreId)
                    ? _activeStoreId
                    : null;
                return Padding(
                  padding: const EdgeInsets.fromLTRB(MitlistSpacing.md,
                      MitlistSpacing.sm, MitlistSpacing.md, 0),
                  child: Row(
                    children: [
                      AppIcon(
                          name: 'storeOutline',
                          size: 16,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant),
                      const SizedBox(width: MitlistSpacing.xs),
                      Text(
                        l10n.scanReviewStoreLabel,
                        style: MitlistTypography.labelXSmall(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: MitlistSpacing.xs),
                      Expanded(
                        child: AppDropdown<String>(
                          key: ValueKey(selectedId),
                          value: selectedId,
                          hint: l10n.scannerChooseStore,
                          items: stores
                              .map((s) => DropdownMenuItem(
                                    value: s.id,
                                    child: Text(s.label),
                                  ))
                              .toList(),
                          onChanged: _onStoreChanged,
                        ),
                      ),
                    ],
                  ),
                );
              },
              orElse: () => const SizedBox.shrink(),
            ),

            Expanded(
              child: ReorderableListView.builder(
                header: _addedTo == null || _added == 0
                    ? null
                    : Text(
                        l10n.listDetailItemsAdded(_added),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                padding: const EdgeInsets.all(MitlistSpacing.md),
                buildDefaultDragHandles: false,
                onReorderItem: _onReorder,
                itemCount: flatEntries.length +
                    (_ignored.isNotEmpty ? _ignored.length + 2 : 0) +
                    (_suggestions.isNotEmpty ? _suggestions.length + 2 : 0),
                itemBuilder: (context, index) {
                  // Main items + headers
                  if (index < flatEntries.length) {
                    final entry = flatEntries[index];
                    if (entry.isHeader) {
                      final aisle = entry.aisleLabel;
                      return aisle == null
                          ? _SectionLabel(
                              key: const ValueKey('unsure_header'),
                              label: l10n.scanReviewNotSure,
                            )
                          : _AisleHeader(
                              key: ValueKey('h_$aisle'),
                              label: aisle,
                            );
                    }
                    final itemIdx = entry.itemIndex!;
                    return _PredictionTile(
                      key: ValueKey('i_${entry.prediction!.id}'),
                      index: itemIdx,
                      prediction: entry.prediction!,
                      allowReview: _ocrTrainingCaptureEnabled,
                      draggable: !_unsure.contains(entry.prediction!.id),
                      onChanged: (u) => _updateItem(itemIdx, u),
                      onRemove: () => _removeItem(itemIdx),
                    );
                  }

                  // Suggestions section (Phase 6)
                  final afterItems = index - flatEntries.length;
                  if (_suggestions.isNotEmpty) {
                    if (afterItems == 0) {
                      return _SectionLabel(
                        key: const ValueKey('sug_header'),
                        label: l10n.scanReviewYouMightNeed,
                      );
                    }
                    if (afterItems == 1) {
                      return _SuggestionRow(
                        key: const ValueKey('sug_chips'),
                        suggestions: _suggestions,
                        onAdd: _addSuggestion,
                      );
                    }
                  }

                  // Ignored section
                  final afterSuggestions =
                      _suggestions.isNotEmpty ? afterItems - 2 : afterItems;
                  if (_ignored.isNotEmpty) {
                    if (afterSuggestions == 0) {
                      return _SectionLabel(
                        key: const ValueKey('ign_header'),
                        label: l10n.scanReviewIgnored,
                      );
                    }
                    final ignoredIdx = afterSuggestions - 1;
                    if (ignoredIdx >= 0 && ignoredIdx < _ignored.length) {
                      return _IgnoredTile(
                        key: ValueKey('ign_$ignoredIdx'),
                        prediction: _ignored[ignoredIdx],
                        onRestore: () => _restoreIgnored(ignoredIdx),
                      );
                    }
                  }

                  return const SizedBox.shrink(key: ValueKey('_noop'));
                },
              ),
            ),

            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(MitlistSpacing.md),
                child: SizedBox(
                  width: double.infinity,
                  child: AppButton(
                    text: _isAdding ? l10n.commonAdding : ctaLabel,
                    onPressed: _items.isEmpty || _isAdding ? null : _addToList,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NewListSheet extends StatefulWidget {
  const _NewListSheet();

  @override
  State<_NewListSheet> createState() => _NewListSheetState();
}

class _NewListSheetState extends State<_NewListSheet> {
  late final TextEditingController _controller;
  bool _controllerInitialized = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_controllerInitialized) {
      _controller.text = AppLocalizations.of(context)!.scanReviewScannedList;
      _controllerInitialized = true;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) return;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppInput(
          controller: _controller,
          label: l10n.commonListName,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: MitlistSpacing.md),
        AppButton(
          text: l10n.scanReviewCreateList,
          onPressed: _submit,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Aisle section header — non-draggable
// ---------------------------------------------------------------------------

class _AisleHeader extends StatelessWidget {
  final String label;
  const _AisleHeader({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
        top: MitlistSpacing.md,
        bottom: MitlistSpacing.xs,
      ),
      // The aisle is kept by its key (a store's own name or a category code);
      // the heading shows it in the reader's words.
      child: _HeadingText(aisleLabel(AppLocalizations.of(context)!, label)),
    );
  }
}

// ---------------------------------------------------------------------------
// Generic section label (Ignored / Suggestions)
// ---------------------------------------------------------------------------

class _SectionLabel extends StatelessWidget {
  final String label;
  const _SectionLabel({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
          top: MitlistSpacing.lg, bottom: MitlistSpacing.xs),
      child: _HeadingText(label),
    );
  }
}

/// A section heading in the review, styled like the shopping trip's: the
/// words in sentence case, muted, no rule or icon.
class _HeadingText extends StatelessWidget {
  const _HeadingText(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      header: true,
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Suggestion chips row (Phase 6)
// ---------------------------------------------------------------------------

class _SuggestionRow extends StatelessWidget {
  final List<GrocerySuggestion> suggestions;
  final ValueChanged<GrocerySuggestion> onAdd;

  const _SuggestionRow({
    super.key,
    required this.suggestions,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
      child: Wrap(
        spacing: MitlistSpacing.xs,
        runSpacing: MitlistSpacing.xs,
        children: suggestions
            .map((s) => Tooltip(
                  message: s.reason,
                  excludeFromSemantics: true,
                  child: AppChip(
                    label: s.displayName,
                    leading: const AppIcon(name: 'plus', size: 14),
                    onSelected: (_) => onAdd(s),
                  ),
                ))
            .toList(),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Prediction tile — drag handle + confidence state
// ---------------------------------------------------------------------------

class _PredictionTile extends StatelessWidget {
  final int index;
  final GroceryPrediction prediction;
  final bool allowReview;
  final bool draggable;
  final ValueChanged<GroceryPrediction> onChanged;
  final VoidCallback onRemove;

  const _PredictionTile({
    super.key,
    required this.index,
    required this.prediction,
    this.allowReview = false,
    this.draggable = true,
    required this.onChanged,
    required this.onRemove,
  });

  Color _stateColor(BuildContext context) {
    return switch (prediction.confidenceLevel) {
      ConfidenceLevel.autoAccept => Theme.of(context).colorScheme.tertiary,
      ConfidenceLevel.review => MitlistTones.of(context).warningText,
      ConfidenceLevel.ask => Theme.of(context).colorScheme.error,
    };
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final l10n = AppLocalizations.of(context)!;
    final stateColor = _stateColor(context);
    final needsAction =
        prediction.confidenceLevel != ConfidenceLevel.autoAccept;
    final leadWithRaw = prediction.leadsWithWrittenText;
    final headline = prediction.listName;
    final showGuess = leadWithRaw &&
        prediction.canonicalItemId != null &&
        prediction.displayName.toLowerCase() !=
            prediction.cleanName.toLowerCase();

    // A plain row like a list line. One mark says how sure the reading is:
    // a check when it is, a pencil (amber, or red when it could not be
    // read) when it wants a look.
    return Material(
      type: MaterialType.transparency,
      child: AppTapAround(
        ink: true,
        onTap: needsAction || allowReview ? () => _openEditor(context) : null,
        onRemove: onRemove,
        removeLabel: l10n.commonRemove,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant),
            ),
          ),
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.xs),
          child: Row(
            children: [
              if (draggable)
                ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
                    child: AppIcon(
                      name: 'dragHandle',
                      size: 18,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              if (draggable) const SizedBox(width: MitlistSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TapWords(
                      hint: needsAction || allowReview
                          ? l10n.scanReviewEditItem
                          : null,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              headline,
                              style: textTheme.titleSmall,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (prediction.quantity != 1 ||
                              prediction.unit.isNotEmpty)
                            Text(
                              _qtyLabel(),
                              style: MitlistTypography.figure(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (showGuess)
                      Text(
                        l10n.scanReviewBestGuess(prediction.displayName),
                        style: textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    else if (needsAction &&
                        prediction.rawText.toLowerCase() !=
                            prediction.displayName.toLowerCase())
                      Text(
                        l10n.scanReviewReadAs(prediction.rawText),
                        style: textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (needsAction && prediction.alternatives.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: MitlistSpacing.xs),
                        child: Wrap(
                          spacing: MitlistSpacing.xs,
                          runSpacing: MitlistSpacing.xs,
                          children: prediction.alternatives
                              .take(3)
                              .map((alt) => AppChip(
                                    label: alt.displayName,
                                    onSelected: (_) => onChanged(
                                      (alt.canonicalItemId == null
                                              ? prediction.unlinked()
                                              : prediction)
                                          .copyWith(
                                        displayName: alt.displayName,
                                        canonicalItemId: alt.canonicalItemId,
                                        confidenceLevel:
                                            ConfidenceLevel.autoAccept,
                                        confidenceScore: 1.0,
                                      ),
                                    ),
                                  ))
                              .toList(),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: MitlistSpacing.sm),
              if (needsAction || allowReview)
                AppIcon(name: 'editOutline', size: 18, color: stateColor)
              else
                AppIcon(
                    name: 'checkCircleOutline', size: 18, color: stateColor),
              IconButton(
                tooltip: l10n.scanReviewRemoveItem(prediction.displayName),
                onPressed: onRemove,
                icon: AppIcon(
                    name: 'xMark',
                    size: 18,
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _qtyLabel() {
    if (prediction.quantity != 1 && prediction.unit.isNotEmpty) {
      return '${_fmtQty(prediction.quantity)} ${prediction.unit}';
    }
    if (prediction.quantity != 1) return '×${_fmtQty(prediction.quantity)}';
    if (prediction.unit.isNotEmpty) return prediction.unit;
    return '';
  }

  String _fmtQty(double q) =>
      q == q.roundToDouble() ? q.round().toString() : q.toString();

  void _openEditor(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    showAppBottomSheet<void>(
      context: context,
      title: l10n.scanReviewEditItem,
      body: _ItemEditorSheet(prediction: prediction, onSave: onChanged),
    );
  }
}

// ---------------------------------------------------------------------------
// Ignored tile
// ---------------------------------------------------------------------------

class _IgnoredTile extends StatelessWidget {
  final GroceryPrediction prediction;
  final VoidCallback onRestore;

  const _IgnoredTile(
      {super.key, required this.prediction, required this.onRestore});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.xs),
      child: Row(
        children: [
          AppIcon(
              name: 'removeDoneOutline',
              size: 14,
              color: Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(width: MitlistSpacing.sm),
          Expanded(
            child: Text(
              // What is on the paper, struck through only if it was crossed
              // out there; print set aside as not-a-list-line is not.
              prediction.cleanName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    decoration: prediction.markStatus == MarkStatus.crossedOut
                        ? TextDecoration.lineThrough
                        : null,
                  ),
            ),
          ),
          AppButton(
            text: AppLocalizations.of(context)!.scanReviewRestore,
            onPressed: onRestore,
            variant: AppButtonVariant.ghost,
            size: AppButtonSize.sm,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Item editor bottom sheet
// ---------------------------------------------------------------------------

class _ItemEditorSheet extends StatefulWidget {
  final GroceryPrediction prediction;
  final ValueChanged<GroceryPrediction> onSave;

  const _ItemEditorSheet({required this.prediction, required this.onSave});

  @override
  State<_ItemEditorSheet> createState() => _ItemEditorSheetState();
}

class _ItemEditorSheetState extends State<_ItemEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _unitCtrl;
  String? _selectedAltId;
  bool _selectingAlternative = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.prediction.displayName);
    _nameCtrl.addListener(_clearSelectedAlternative);
    _qtyCtrl = TextEditingController(
        text: widget.prediction.quantity == 1
            ? ''
            : _fmtQty(widget.prediction.quantity));
    _unitCtrl = TextEditingController(text: widget.prediction.unit);
  }

  @override
  void dispose() {
    _nameCtrl.removeListener(_clearSelectedAlternative);
    _nameCtrl.dispose();
    _qtyCtrl.dispose();
    _unitCtrl.dispose();
    super.dispose();
  }

  void _save() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final qty = double.tryParse(_qtyCtrl.text.replaceAll(',', '.')) ?? 1;
    // Another name typed is another thing: the scan's guess goes with the old
    // one.
    final renamed =
        normaliseText(name) != normaliseText(widget.prediction.displayName);
    final chosen = _selectedAltId;
    widget.onSave((renamed && chosen == null
            ? widget.prediction.unlinked()
            : widget.prediction)
        .copyWith(
      displayName: name,
      canonicalItemId: chosen,
      quantity: qty,
      unit: _unitCtrl.text.trim(),
      confidenceLevel: ConfidenceLevel.autoAccept,
      confidenceScore: 1.0,
      userConfirmed: true,
    ));
    Navigator.of(context).pop();
  }

  String _fmtQty(double q) =>
      q == q.roundToDouble() ? q.round().toString() : q.toString();

  void _clearSelectedAlternative() {
    if (_selectingAlternative) return;
    _selectedAltId = null;
  }

  void _selectAlternative(ResolveAlternative alternative) {
    _selectingAlternative = true;
    _selectedAltId = alternative.canonicalItemId;
    _nameCtrl.text = alternative.displayName;
    _nameCtrl.selection = TextSelection.collapsed(
      offset: _nameCtrl.text.length,
    );
    _selectingAlternative = false;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.prediction.rawText.toLowerCase() !=
            widget.prediction.displayName.toLowerCase())
          Padding(
            padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
            child: Text(
              l10n.scanReviewOCRSaw(widget.prediction.rawText),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
        AppInput(controller: _nameCtrl, label: l10n.scanReviewItemName),
        const SizedBox(height: MitlistSpacing.sm),
        Row(
          children: [
            Expanded(
              child: AppInput(
                controller: _qtyCtrl,
                label: l10n.scanReviewQty,
                keyboardType: TextInputType.number,
              ),
            ),
            const SizedBox(width: MitlistSpacing.sm),
            Expanded(
                child: AppInput(
                    controller: _unitCtrl, label: l10n.scanReviewUnit)),
          ],
        ),
        const SizedBox(height: MitlistSpacing.md),
        if (widget.prediction.alternatives.isNotEmpty) ...[
          Text(
            l10n.scanReviewDidYouMean,
            style: MitlistTypography.labelXSmall(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: MitlistSpacing.xs),
          Wrap(
            spacing: MitlistSpacing.xs,
            children: widget.prediction.alternatives
                .map((alt) => AppChip(
                      label: alt.displayName,
                      onSelected: (_) => _selectAlternative(alt),
                    ))
                .toList(),
          ),
          const SizedBox(height: MitlistSpacing.md),
        ],
        AppButton(text: l10n.commonConfirm, onPressed: _save),
      ],
    );
  }
}
