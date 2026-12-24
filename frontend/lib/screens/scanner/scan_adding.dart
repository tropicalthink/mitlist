import '../../models/list_models.dart';
import '../../repositories/list_repository.dart';
import '../../services/learning_service.dart';
import '../../services/scan/canonical_link_service.dart';
import '../../services/scan/resolution/string_sim.dart' show normaliseText;
import '../../services/scan/scan_models.dart';
import '../../utils/list_line_match.dart';
import '../../utils/silent_failure.dart';
import 'scan_choices.dart';

/// What a scan teaches: a word on the paper, and what a person said it is, or
/// null for "not that".
typedef ScanLesson = ({GroceryPrediction read, ScanThing? means});

/// Puts a checked scan on a list, and takes it back again.
///
/// It holds what it needs itself: the undo is pressed on another screen, long
/// after the check is gone.
class ScanAdding {
  ScanAdding({
    required ListRepository lists,
    required LearningService learning,
    required CanonicalLinkService links,
    required this.groupId,
    required this.userId,
    required this.listId,
    this.isNew = false,
  })  : _lists = lists,
        _learning = learning,
        _links = links;

  final ListRepository _lists;
  final LearningService _learning;
  final CanonicalLinkService _links;
  final String groupId, userId, listId;

  /// The list was made for this scan, so it goes with it.
  final bool isNew;

  /// How many lines went on, and what was there already, as the list spells it.
  int added = 0;
  final List<String> alreadyThere = [];

  final List<Future<void> Function()> _undo = [];
  final List<Lesson> _lessons = [];

  /// [thing] with the household's own name for it, where there is one. Only for
  /// what a person said: a word the scanner is sure of has it already.
  Future<ScanThing> link(ScanThing thing) async {
    if (thing.canonicalItemId != null) return thing;
    try {
      return ScanThing(
        thing.name,
        quantity: thing.quantity,
        unit: thing.unit,
        canonicalItemId:
            await _links.resolveHighConfidence(thing.name, groupId),
      );
    } catch (e, st) {
      reportSilentFailure(e, st);
      return thing;
    }
  }

  /// Each word as the add line takes it typed: one already open is left alone,
  /// a ticked one comes back, an amount tops up the line of its unit, and a
  /// word twice on the paper is added once. One at a time: each write places
  /// its row after the ones already stored, so writes run side by side would
  /// all take the same place.
  Future<void> add(List<ScanThing> things) async {
    final lines = [...await _lists.getItemsToMergeWith(listId)];
    final seen = <String>{};
    for (final thing in things) {
      if (!seen.add(normaliseText(thing.name))) continue;
      final match = lineFor(lines, thing);
      final ListItem written;
      if (thing.bare && match != null) {
        if (!match.checked) {
          alreadyThere.add(match.name);
          continue;
        }
        final last = lines.fold<int>(
            -1, (max, line) => line.position > max ? line.position : max);
        written = await _lists.updateItemOfflineFirst(
          listId,
          match.id,
          UpdateListItemRequest(
            checked: false,
            // Parked at the bottom, where a new line would land.
            position: match.position == last ? null : last + 1,
          ),
        );
        _undo.add(() => _lists.updateItemOfflineFirst(
              listId,
              match.id,
              UpdateListItemRequest(checked: true, position: match.position),
            ));
      } else if (thing.bare) {
        written = await _lists.createItemOfflineFirst(
          listId,
          CreateListItemRequest(
            name: thing.name,
            quantity: thing.quantity,
            unit: thing.unit,
            canonicalItemId: thing.canonicalItemId,
          ),
          addedBy: userId,
        );
        _undo.add(() => _lists.deleteItemOfflineFirst(listId, written.id));
      } else {
        written = await _lists.addItemAmountOfflineFirst(
          listId,
          name: match?.name ?? thing.name,
          amount: thing.quantity,
          unit: thing.unit,
          canonicalItemId: thing.canonicalItemId,
          addedBy: userId,
        );
        final before = lines.where((line) => line.id == written.id).firstOrNull;
        _undo.add(before == null
            ? () => _lists.deleteItemOfflineFirst(listId, written.id)
            : () => _lists.updateItemOfflineFirst(
                  listId,
                  before.id,
                  UpdateListItemRequest(
                      quantity: before.quantity, checked: before.checked),
                ));
      }
      lines
        ..removeWhere((line) => line.id == written.id)
        ..add(written);
      added++;
    }
  }

  /// The line of [lines] that [thing] goes onto, as the add line decides it.
  static ListItem? lineFor(List<ListItem> lines, ScanThing thing) =>
      matchingThing(lines, thing.name, unit: thing.bare ? null : thing.unit);

  /// Learned with the add and not before: until then every change can still be
  /// taken back.
  Future<void> learn(List<ScanLesson> lessons) async {
    try {
      for (final (:read, :means) in lessons) {
        final word = read.cleanName;
        if (read.itemName == null) continue;
        final Lesson? lesson;
        if (means == null) {
          final guess = read.canonicalItemId;
          if (guess == null) continue;
          lesson = await _learning.wordIsNot(
            groupId: groupId,
            userId: userId,
            word: word,
            canonicalItemId: guess,
          );
        } else {
          if (normaliseText(word) == normaliseText(means.name)) continue;
          final id = means.canonicalItemId ??
              await _links.resolveHighConfidence(means.name, groupId);
          if (id == null) continue;
          // "Poulet" read where the paper says "pommes": poulet still means
          // chicken.
          final other = await _links.resolveHighConfidence(word, groupId);
          if (other != null && other != id) continue;
          // Keyed on the cleaned name: the raw line still carries bullets and
          // quantities ("- 2 Milch") that no later lookup will ever match.
          lesson = await _learning.wordMeans(
            groupId: groupId,
            userId: userId,
            word: word,
            canonicalItemId: id,
          );
        }
        if (lesson != null) _lessons.add(lesson);
      }
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  /// Unless somebody put something on it since. Where that cannot be asked, a
  /// list the household may have seen stays.
  Future<void> _dropList() async {
    await _lists.refreshItems(listId).timeout(const Duration(seconds: 5));
    if ((await _lists.getItemsByListOnce(listId)).isNotEmpty) return;
    await _lists.deleteListOfflineFirst(listId);
  }

  /// The list as it was before, and nothing learned.
  Future<void> undo() async {
    for (final step in [
      ..._undo.reversed,
      for (final lesson in _lessons) () => _learning.takeBack(lesson),
      if (isNew) _dropList,
    ]) {
      try {
        await step();
      } catch (e, st) {
        reportSilentFailure(e, st);
      }
    }
    _undo.clear();
    _lessons.clear();
  }
}
