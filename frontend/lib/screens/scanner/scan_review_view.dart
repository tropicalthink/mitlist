import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../config/scan_config.dart';
import '../../l10n/app_localizations.dart';
import '../../models/list_models.dart';
import '../../moments/moment.dart';
import '../../moments/moment_director.dart';
import '../../providers/grocery_provider.dart';
import '../../providers/list_provider.dart';
import '../../providers/ocr_provider.dart';
import '../../services/canonical_display.dart' show groceryDisplayLang;
import '../../services/scan/extraction_service.dart';
import '../../services/scan/ocr_training_data_service.dart';
import '../../services/scan/resolution/string_sim.dart' show normaliseText;
import '../../services/scan/resolve_result.dart';
import '../../services/scan/scan_models.dart';
import '../../services/words/word_list.dart' show WordList;
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../utils/friendly_error.dart';
import '../../utils/silent_failure.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_input.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/page_keys.dart';
import '../../widgets/spinner.dart';
import 'scan_adding.dart';
import 'scan_choices.dart';
import 'scan_line.dart';
import 'scan_photo.dart';
import 'smart_capture_launcher.dart';
import 'unfinished_scan.dart';

const _uuid = Uuid();
const _newListSentinel = '__new__';

/// One photo of the list: while it is read, and what came of it.
class _Sheet {
  _Sheet(this.bytes);

  final Uint8List? bytes;
  ui.Image? image;
  PageSeen? seen;
  bool reading = false, failed = false;
  String engine = '';

  /// In the order of the paper.
  List<ScanLine> lines = [];

  /// The language it is written in.
  String lang = groceryDisplayLang;

  /// Crossed out on it, or no line of the list.
  List<ScanLine> leftOut = [];

  /// Pointed at on the photo, or added by hand.
  final List<ScanLine> added = [];

  Iterable<ScanLine> get all => lines.followedBy(leftOut).followedBy(added);

  void take(GroceryScanResult result) {
    engine = result.engine;
    final read = <ScanLine>[];
    for (final item in result.items.reversed) {
      final after = read.lastOrNull;
      final rest = after?.read.place != null &&
          item.place != null &&
          goesOn(item.place!, after!.read.place!);
      read.add(ScanLine(item, next: rest ? after : null));
    }
    lines = read.reversed.toList();
    lang = WordList.shipped.languageOf(
        [for (final line in lines) line.read.cleanName], groceryDisplayLang);
    leftOut = [for (final item in result.ignored) ScanLine.leftOut(item)];
  }

  /// Everything but the photo, for [_Sheet.fromJson].
  List<Object?> toJson() => [
        lang,
        for (final some in [lines, leftOut, added])
          [for (final line in some) line.toJson()],
      ];

  factory _Sheet.fromJson(List json) {
    final [String lang, List lines, List leftOut, List added] = json;
    final sheet = _Sheet(null)..lang = lang;
    ScanLine? after;
    for (final line in lines.reversed) {
      final joined = after?.read.place, one = ScanLine.fromJson(line as List);
      final rest =
          joined != null && one.place != null && goesOn(one.place!, joined);
      after = rest ? ScanLine.fromJson(line, next: after) : one;
      sheet.lines.insert(0, after);
    }
    sheet.leftOut = [
      for (final line in leftOut) ScanLine.fromJson(line as List)
    ];
    sheet.added
        .addAll([for (final line in added) ScanLine.fromJson(line as List)]);
    return sheet;
  }
}

/// The check: a photographed list beside what was read on it. Whatever was
/// read stands ready to go on the list with one tap; the lines the scanner is
/// not sure of come first, each with its own piece of the paper.
///
/// Give it a [photo] and it reads it itself, the photo on screen meanwhile; or
/// a [scanResult] that is there already; or the [unfinished] check that the app
/// was closed in the middle of ([UnfinishedScan]).
class ScanReviewScreen extends ConsumerStatefulWidget {
  const ScanReviewScreen({
    super.key,
    this.photo,
    this.scanResult,
    this.unfinished,
    required this.groupId,
    required this.userId,
    this.targetListId,
    this.targetListName,
  }) : assert(photo != null || scanResult != null || unfinished != null);

  final Uint8List? photo;
  final GroceryScanResult? scanResult;
  final List<Object?>? unfinished;
  final String groupId;
  final String userId;
  final String? targetListId;
  final String? targetListName;

  @override
  ConsumerState<ScanReviewScreen> createState() => _ScanReviewScreenState();
}

class _ScanReviewScreenState extends ConsumerState<ScanReviewScreen> {
  final List<_Sheet> _sheets = [];
  ScanLine? _editing;
  final _typed = TextEditingController();
  bool _adding = false, _touched = false;

  /// What the list holds already, to say so before the add.
  List<ListItem> _there = const [];

  @override
  void initState() {
    super.initState();
    final result = widget.scanResult;
    if (widget.unfinished case final sheets?) {
      _sheets.addAll([for (final s in sheets) _Sheet.fromJson(s as List)]);
      _touched = true;
      _keep();
    } else if (result != null) {
      final sheet = _Sheet(result.imageBytes)..take(result);
      _sheets.add(sheet);
      unawaited(_draw(sheet));
    } else {
      _read(widget.photo!);
    }
    unawaited(_lookAtList());
  }

  Size? _page;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A turned phone lays everything out anew: the line in hand stays in view.
    final page = MediaQuery.sizeOf(context);
    if (_page != null && page != _page) {
      if (_editing case final line?) _show(line);
    }
    _page = page;
  }

  @override
  void dispose() {
    for (final sheet in _sheets) {
      sheet.image?.dispose();
    }
    _typed.dispose();
    // Added or left: either way it is finished.
    unawaited(UnfinishedScan.drop(widget.userId));
    super.dispose();
  }

  /// Best effort: without it the check only does not outlive the app.
  void _keep() {
    final count = _things.length + _open;
    unawaited((count == 0
            ? UnfinishedScan.drop(widget.userId)
            : UnfinishedScan.keep(
                userId: widget.userId,
                groupId: widget.groupId,
                listId: widget.targetListId,
                count: count,
                sheets: [for (final sheet in _sheets) sheet.toJson()],
              ))
        .catchError(reportSilentFailure));
  }

  Future<void> _lookAtList() async {
    final listId = widget.targetListId;
    if (listId == null) return;
    try {
      final lists = await ref.read(listRepositoryProvider.future);
      final there = await lists.getItemsToMergeWith(listId);
      if (mounted) setState(() => _there = there);
    } catch (e, st) {
      // Only what the rows say depends on it; the add looks again.
      reportSilentFailure(e, st);
    }
  }

  // ---------------------------------------------------------------------------
  // Photos
  // ---------------------------------------------------------------------------

  Future<void> _draw(_Sheet sheet) async {
    final bytes = sheet.bytes;
    if (bytes == null) return;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (!mounted || !_sheets.contains(sheet)) return frame.image.dispose();
      setState(() => sheet.image = frame.image);
    } catch (e, st) {
      // The lines stand without their pieces.
      reportSilentFailure(e, st);
    }
  }

  /// Reads [photo] into a sheet of its own, in place of [instead].
  void _read(Uint8List photo, {_Sheet? instead}) {
    final sheet = _Sheet(photo)..reading = true;
    if (instead == null) {
      _sheets.add(sheet);
    } else {
      _sheets[_sheets.indexOf(instead)] = sheet;
      instead.image?.dispose();
    }
    unawaited(_draw(sheet));
    unawaited(_readInto(sheet));
  }

  Future<void> _readInto(_Sheet sheet) async {
    bool gone() => !mounted || !_sheets.contains(sheet);
    try {
      // Without the words the reader would know nothing by name.
      await ref.read(grocerySeedProvider.future);
      final pipeline = await ref.read(scanPipelineProvider.future);
      final result = await pipeline.run(
        imageBytes: sheet.bytes!,
        groupId: widget.groupId,
        onSeen: (seen) {
          if (!gone()) setState(() => sheet.seen = seen);
        },
      );
      if (gone()) return;
      setState(() => sheet.take(result));
      _keep();
    } catch (e, stack) {
      debugPrint('list scan failed: $e\n$stack');
      if (gone()) return;
      setState(() => sheet.failed = true);
    }
    setState(() => sheet.reading = false);
  }

  Future<void> _anotherPhoto({_Sheet? instead}) async {
    final l10n = AppLocalizations.of(context)!;
    final source = await pickCaptureSource(context,
        title: instead == null ? l10n.scanCheckAddPhoto : l10n.scanCheckRetake);
    if (source == null || !mounted) return;
    final taken = await pickSmartCapture(context, source: source, look: false);
    if (taken == null || !mounted) return;
    _put(() => _read(taken.originalBytes, instead: instead));
  }

  // ---------------------------------------------------------------------------
  // Putting lines right
  // ---------------------------------------------------------------------------

  void _put(VoidCallback change) {
    setState(() {
      _touched = true;
      change();
    });
    _keep();
  }

  /// Opens [line] for typing: its words are marked, not its amount, so the
  /// next key replaces what was read wrong and keeps what was read right.
  void _edit(ScanLine line) {
    _finishTyping();
    final shown = (line.says ?? line.choices.firstOrNull);
    final text = shown?.written ?? '';
    final name = shown?.things.length == 1 ? shown!.things.single.name : text;
    _typed.value = TextEditingValue(
      text: text,
      selection: TextSelection(
        baseOffset: text.length - name.length,
        extentOffset: text.length,
      ),
    );
    setState(() => _editing = line);
    _show(line);
  }

  /// Brings [line] into view once it is laid out.
  void _show(ScanLine line) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = line.key.currentContext;
      if (!mounted || row == null) return;
      unawaited(Scrollable.ensureVisible(
        row,
        alignment: 0.3,
        duration: MitlistAnimations.resolve(
            context, SpringCurve.settleTime(MitlistSprings.settle)),
        curve: const SpringCurve(MitlistSprings.settle),
      ));
    });
  }

  void _say(ScanLine line, ScanChoice? choice) => _put(() {
        line.say(choice);
        if (identical(_editing, line)) _editing = null;
        _dropEmpty();
      });

  /// What stands typed in the open row counts, whatever is pressed next.
  void _finishTyping() {
    final line = _editing;
    if (line == null) return;
    final says = line.says ?? line.choices.firstOrNull;
    final typed = _typed.text.trim() == (says?.written ?? '')
        ? line.says
        : typedChoice(_typed.text);
    if (!identical(typed, line.says)) return _say(line, typed);
    setState(() {
      _editing = null;
      _dropEmpty();
    });
  }

  void _cancelTyping() => setState(() {
        _editing = null;
        _dropEmpty();
      });

  /// A line added by hand and left empty was never there.
  void _dropEmpty() {
    for (final sheet in _sheets) {
      sheet.added.removeWhere(
          (line) => line.says == null && !identical(line, _editing));
    }
  }

  void _add(_Sheet sheet, {Offset? at}) {
    _finishTyping();
    if (at != null) {
      final hit = sheet.all
          .where((line) => line.place != null && standsOn(line.place!, at))
          .firstOrNull;
      if (hit != null) return _edit(hit);
    }
    final image = sheet.image;
    final line = ScanLine.added(
      _uuid.v4(),
      at == null || image == null
          ? null
          : placeAt(
              at,
              [
                for (final line in sheet.lines)
                  if (line.place case final at?) at,
              ],
              Size(image.width.toDouble(), image.height.toDouble()),
            ),
    );
    sheet.added.add(line);
    _edit(line);
    if (line.place != null && image != null && kOneScanner) {
      unawaited(_readPiece(line, image));
    }
  }

  /// Reads the piece of the photo a person pointed at once more, alone: what
  /// was overlooked on the page is often read then.
  Future<void> _readPiece(ScanLine line, ui.Image image) async {
    try {
      final piece = await ScanPiece.cut(image, line.place!);
      if (piece == null || !mounted) return;
      final words = await ref
          .read(appDatabaseProvider)
          .getHouseholdVocabulary(widget.groupId);
      if (!mounted) return;
      final lines =
          await ref.read(ocrServiceProvider).recognise(piece, household: words);
      if (!mounted || lines.isEmpty) return;
      final best = lines
          .reduce((a, b) => (b.confidence ?? 0) > (a.confidence ?? 0) ? b : a);
      final item = ExtractionService().extract(best);
      setState(() => line.choices = scanChoices(GroceryPrediction(
            id: line.read.id,
            rawText: item.rawText,
            itemName: item.itemName,
            displayName: item.itemName,
            quantity: item.quantity,
            unit: item.unit,
            alternatives: [
              for (final other in item.alternatives)
                if (other.text.isNotEmpty)
                  ResolveAlternative(displayName: other.text),
            ],
          )));
    } catch (e, st) {
      // It can still be typed.
      reportSilentFailure(e, st);
    }
  }

  // ---------------------------------------------------------------------------
  // Adding
  // ---------------------------------------------------------------------------

  Iterable<ScanLine> get _lines => _sheets.expand((sheet) => sheet.all);

  List<ScanThing> get _things =>
      [for (final line in _lines) ...?line.says?.things];

  /// The lines that are left open: not on the list, and nobody said so.
  int get _open =>
      _lines.where((line) => line.asks && line.says == null).length;

  Future<void> _addToList() async {
    _finishTyping();
    if (_things.isEmpty) return;
    final l10n = AppLocalizations.of(context)!;
    final target = await _resolveTargetList();
    if (target == null || !mounted) return;
    setState(() => _adding = true);
    final adding = ScanAdding(
      lists: await ref.read(listRepositoryProvider.future),
      learning: ref.read(learningServiceProvider),
      links: ref.read(canonicalLinkServiceProvider),
      groupId: widget.groupId,
      userId: widget.userId,
      listId: target.id,
      isNew: target.isNew,
    );
    try {
      await adding.learn(_lessons);
      await adding.add([
        for (final line in _lines.toList())
          for (final thing in line.says?.things ?? const <ScanThing>[])
            line.byHand ? await adding.link(thing) : thing,
      ]);
    } catch (e) {
      // Half a list is no list: what went on comes off, and the check stands
      // as it was.
      await adding.undo();
      if (!mounted) return;
      setState(() => _adding = false);
      AppToast.error(context, friendlyErrorMessage(e, l10n));
      return;
    }
    unawaited(_keepForTraining());
    if (mounted) _close(adding);
  }

  List<ScanLesson> get _lessons => [
        for (final line in _lines)
          if (line.byHand && !line.isAdded && line.says?.things.length == 1)
            (read: line.read, means: line.says!.things.single)
          else if (line.refused &&
              // Only a guess is refused. A line that was read right and left
              // out is still what it says.
              line.read.confidenceLevel == ConfidenceLevel.review)
            (read: line.read, means: null),
      ];

  /// Best effort and on this device only, where the person said yes to it.
  Future<void> _keepForTraining() async {
    try {
      for (final sheet in _sheets) {
        final bytes = sheet.bytes;
        if (bytes == null) continue;
        await OcrTrainingDataService().recordReviewedLines(
          userId: widget.userId,
          imageBytes: bytes,
          engine: sheet.engine,
          items: [
            for (final line in sheet.lines)
              if (line.byHand &&
                  line.says?.things.length == 1 &&
                  !line.says!.withNext &&
                  // An upright box cuts a slanted line in pieces.
                  (line.read.place?.radians ?? 0).abs() < 0.2)
                line.read.copyWith(
                  displayName: line.says!.things.single.name,
                  quantity: line.says!.things.single.quantity,
                  unit: line.says!.things.single.unit,
                  userConfirmed: true,
                ),
          ],
        );
      }
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  void _close(ScanAdding adding) {
    final l10n = AppLocalizations.of(context)!;
    // Shown here, where every scan ends, and kept by the messenger on the
    // screen underneath. Nothing new is no silence: it says why.
    if (adding.added > 0) {
      // The scan is closed (plan 072): its one haptic, and the list's name
      // when the day's words allow.
      final listName = widget.targetListName;
      final play = MomentDirector.of(context)
          .play(ScanAdded(widget.targetListId ?? 'scan'));
      AppToast.undo(
        context,
        message: play.words && listName != null
            ? l10n.momentScanAdded(adding.added, listName)
            : l10n.listDetailItemsAdded(adding.added),
        haptic: false,
        onUndo: adding.undo,
      );
    } else if (adding.alreadyThere.length == 1) {
      AppToast.info(context,
          l10n.listDetailItemAlreadyOnList(adding.alreadyThere.single));
    } else {
      AppToast.info(
          context, l10n.scanAllAlreadyOnList(adding.alreadyThere.length));
    }
    _touched = false;
    Navigator.of(context).pop();
  }

  /// Leaving with work done here and on no list.
  Future<void> _confirmLeave() async {
    final l10n = AppLocalizations.of(context)!;
    final count = _things.length;
    final leave = await showAppDialog<bool>(
      context: context,
      title: l10n.scanReviewNotAddedYet(count),
      body: Text(_things.map((thing) => thing.name).join(', '),
          maxLines: 6, overflow: TextOverflow.ellipsis),
      actions: [
        AppButton(
          text: l10n.scanReviewLeaveOut,
          variant: AppButtonVariant.outline,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
        AppButton(
          text: l10n.scanReviewAddItems(count),
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
      ],
    );
    if (leave == null || !mounted) return;
    if (!leave) return _addToList();
    setState(() => _touched = false);
    Navigator.of(context).pop();
  }

  Future<({String id, bool isNew})?> _resolveTargetList() async {
    final targetListId = widget.targetListId;
    if (targetListId != null) return (id: targetListId, isNew: false);

    final picked = await _showListPicker();
    if (picked == null || !mounted) return null;
    if (picked != _newListSentinel) return (id: picked, isNew: false);

    final created = await _createTargetList();
    return created == null ? null : (id: created, isNew: true);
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

  /// From here on the photo stands beside the lines.
  static const _wide = 720.0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final first = _sheets.first;
    final firstLook = _sheets.length == 1 && first.reading;
    return PopScope(
      canPop: !_adding && (!_touched || _things.isEmpty),
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_adding) unawaited(_confirmLeave());
      },
      child: PageKeys(
        onEscape: _editing == null ? null : _cancelTyping,
        child: Scaffold(
          appBar: MitlistAppBar.titleText(
            l10n.scanReviewReviewItems,
            showStandardActions: false,
            leading: IconButton(
              icon: const AppIcon(name: 'arrowLeft'),
              tooltip: l10n.commonBack,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
          body: AnimatedSwitcher(
            duration:
                MitlistAnimations.resolve(context, MitlistAnimations.medium),
            child: firstLook
                ? _Reading(key: const ValueKey('reading'), sheet: first)
                : LayoutBuilder(
                    key: const ValueKey('check'),
                    builder: (context, box) => _check(l10n, box),
                  ),
          ),
          bottomNavigationBar:
              firstLook || _hidesBar || _lines.isEmpty ? null : _bar(l10n),
        ),
      ),
    );
  }

  /// With the phone's keyboard up the room is the row's.
  bool get _hidesBar =>
      _editing != null && MediaQuery.viewInsetsOf(context).bottom > 0;

  Widget _check(AppLocalizations l10n, BoxConstraints box) {
    final wide = box.maxWidth >= _wide && _sheets.length == 1;
    final rows = SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(MitlistSpacing.md, MitlistSpacing.sm,
          MitlistSpacing.md, MitlistSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, sheet) in _sheets.indexed)
            ..._sheetRows(l10n, sheet, i, besidePhoto: wide),
          const SizedBox(height: MitlistSpacing.sm),
          Wrap(
            spacing: MitlistSpacing.sm,
            children: [
              AppButton(
                text: l10n.scanCheckAddLine,
                variant: AppButtonVariant.ghost,
                icon: const AppIcon(name: 'plus'),
                onPressed: () => _add(_sheets.last),
              ),
              if (!_sheets.last.reading)
                AppButton(
                  text: l10n.scanCheckAddPhoto,
                  variant: AppButtonVariant.ghost,
                  icon: const AppIcon(name: 'camera'),
                  onPressed: _anotherPhoto,
                ),
            ],
          ),
        ],
      ),
    );
    if (!wide || _sheets.single.image == null) return rows;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 4,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
                MitlistSpacing.md, MitlistSpacing.sm, 0, MitlistSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _photo(l10n, _sheets.single),
            ),
          ),
        ),
        Expanded(flex: 5, child: rows),
      ],
    );
  }

  List<Widget> _photo(AppLocalizations l10n, _Sheet sheet) => [
        _Heading(l10n.scanCheckMissing),
        ScanPage(
          image: sheet.image!,
          label: l10n.scanCheckPhoto,
          marks: [
            for (final line in sheet.all)
              if (line.place case final at?)
                if (identical(line, _editing))
                  (at, PageMark.here)
                // What stays off stays bright, crossed out or not: one taken for
                // crossed out by mistake is seen.
                else if (line.says != null)
                  (at, PageMark.done),
          ],
          onTap: (at) => _add(sheet, at: at),
        ),
      ];

  List<Widget> _sheetRows(AppLocalizations l10n, _Sheet sheet, int index,
      {required bool besidePhoto}) {
    if (sheet.reading) return [_Reading(sheet: sheet)];
    bool doubtful(ScanLine line) =>
        line.read.confidenceLevel != ConfidenceLevel.autoAccept;
    final unsure = sheet.lines.where(doubtful).toList();
    final rest = sheet.lines.where((line) => !doubtful(line)).toList();
    final hard = sheet.lines.where((line) => line.asks).length;
    return [
      if (_sheets.length > 1) ...[
        if (index > 0) const SizedBox(height: MitlistSpacing.lg),
        _Heading(l10n.scanCheckPhotoNumber(index + 1)),
      ],
      if (sheet.failed || sheet.lines.isEmpty)
        _Again(
          text: sheet.failed ? l10n.scanCouldNotProcess : l10n.scanCheckNothing,
          onAgain: () => _anotherPhoto(instead: sheet),
        )
      else if (hard >= 3 && hard * 2 >= sheet.lines.length)
        _Again(
          text: l10n.scanCheckHard,
          onAgain: () => _anotherPhoto(instead: sheet),
        ),
      if (unsure.isNotEmpty) ...[
        _Heading(
          l10n.scanReviewNotSure,
          hint: hard > 0 ? l10n.scanCheckPick : null,
        ),
        for (final line in unsure) _row(sheet, line),
      ],
      if (rest.isNotEmpty) ...[
        if (unsure.isNotEmpty) _Heading(l10n.scanCheckRest),
        for (final line in rest) _row(sheet, line),
      ],
      if (sheet.leftOut.isNotEmpty) ...[
        _Heading(l10n.scanReviewIgnored),
        for (final line in sheet.leftOut) _row(sheet, line),
      ],
      if (!besidePhoto && sheet.image != null) ..._photo(l10n, sheet),
      for (final line in sheet.added) _row(sheet, line),
    ];
  }

  Widget _row(_Sheet sheet, ScanLine line) => ScanLineRow(
        key: line.key,
        line: line,
        number: sheet.all.toList().indexOf(line) + 1,
        image: sheet.image,
        groupId: widget.groupId,
        editing: identical(line, _editing),
        note: _note(line),
        onEdit: () => _edit(line),
        onSay: (choice) => _say(line, choice),
        onLeaveOut: () => _say(line, null),
        onPutBack: () => _put(line.putBack),
        field: () => ScanLineField(
          key: ValueKey(line.read.id),
          line: line,
          groupId: widget.groupId,
          lang: sheet.lang,
          controller: _typed,
          onDone: (choice) => _say(line, choice),
        ),
      );

  /// What the add will do with [line] where that is not simply adding it.
  String? _note(ScanLine line) {
    final things = line.says?.things;
    if (things == null || things.length != 1) return null;
    final l10n = AppLocalizations.of(context)!;
    final thing = things.single, name = normaliseText(thing.name);
    for (final other in _lines) {
      if (identical(other, line)) break;
      if (other.says?.things.any((t) => normaliseText(t.name) == name) ??
          false) {
        return l10n.scanCheckTwice;
      }
    }
    final match = ScanAdding.lineFor(_there, thing);
    if (match == null || match.checked) return null;
    return thing.bare ? l10n.scanCheckOnList : l10n.scanCheckTopsUp(match.name);
  }

  /// How many lines the add writes.
  int get _count {
    final seen = <String>{};
    var count = 0;
    for (final thing in _things) {
      if (!seen.add(normaliseText(thing.name))) continue;
      final match = ScanAdding.lineFor(_there, thing);
      if (!thing.bare || match == null || match.checked) count++;
    }
    return count;
  }

  Widget _bar(AppLocalizations l10n) {
    final count = _count;
    final listName = widget.targetListName;
    final any = _things.isNotEmpty;
    final open = _open;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(MitlistSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (open > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
                child: Text(
                  l10n.scanCheckOpenLines(open),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
            AppButton(
              // The list's name goes on the button, which has the width for
              // it; in the title it was cut to "Add to Weekly ...".
              text: _adding
                  ? l10n.commonAdding
                  : any && count == 0
                      ? l10n.commonDone
                      : widget.targetListId == null
                          ? l10n.scanReviewAddItemsToList(count)
                          : listName != null
                              ? l10n.scanReviewAddItemsTo(count, listName)
                              : l10n.scanReviewAddItems(count),
              // A list's name may be long, and the text large.
              maxLines: 4,
              onPressed: !any || _adding || _sheets.any((s) => s.reading)
                  ? null
                  : _addToList,
            ),
          ],
        ),
      ),
    );
  }
}

/// The photo while it is read: each line is marked as it is found, and filled
/// in as it is read.
class _Reading extends StatelessWidget {
  const _Reading({super.key, required this.sheet});

  final _Sheet sheet;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final seen = sheet.seen;
    final image = sheet.image;
    final words = Row(
      children: [
        const AppSpinner(size: AppSpinnerSize.sm),
        const SizedBox(width: MitlistSpacing.sm),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Text(l10n.scanReadingList, style: theme.textTheme.bodyLarge),
          ),
        ),
        if (seen != null)
          ExcludeSemantics(
            child: Text(
              l10n.scanCheckProgress(
                  math.min(seen.read + 1, seen.places.length),
                  seen.places.length),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
      ],
    );
    final page = image == null
        ? const SizedBox.shrink()
        : ScanPage(
            image: image,
            label: l10n.scanCheckPhoto,
            marks: [
              for (final (i, at) in (seen?.places ?? const []).indexed)
                (at, i < seen!.read ? PageMark.read : PageMark.found),
            ],
          );
    return Padding(
      padding: const EdgeInsets.all(MitlistSpacing.md),
      child: LayoutBuilder(
        builder: (context, box) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            words,
            const SizedBox(height: MitlistSpacing.md),
            // A page of its own, or a part of one that scrolls.
            box.hasBoundedHeight ? Expanded(child: page) : page,
          ],
        ),
      ),
    );
  }
}

/// A photo that gave little: said quietly, with the way to a better one.
class _Again extends StatelessWidget {
  const _Again({required this.text, required this.onAgain});

  final String text;
  final VoidCallback onAgain;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: MitlistSpacing.sm),
          AppButton(
            text: AppLocalizations.of(context)!.scanCheckRetake,
            variant: AppButtonVariant.outline,
            color: AppButtonColor.neutral,
            icon: const AppIcon(name: 'camera'),
            onPressed: onAgain,
          ),
        ],
      );
}

/// A section's heading, styled like the shopping trip's: the words in sentence
/// case, muted, no rule or icon.
class _Heading extends StatelessWidget {
  const _Heading(this.label, {this.hint});

  final String label;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(
          top: MitlistSpacing.md, bottom: MitlistSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              label,
              style: theme.textTheme.titleSmall
                  ?.copyWith(color: muted, fontWeight: FontWeight.w700),
            ),
          ),
          if (hint case final hint?)
            Text(hint,
                style: theme.textTheme.bodySmall?.copyWith(color: muted)),
        ],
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
