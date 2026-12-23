import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../repositories/grocery_repository.dart' show AisleFeedbackEntry;
import '../storage/app_database.dart';
import '../utils/uuid_validation.dart';
import 'scan/resolution/string_sim.dart';

const _uuid = Uuid();

/// Something the household taught, kept so the change that taught it can be
/// undone ([LearningService.takeBack]) and done again.
class Lesson {
  const Lesson({
    required this.id,
    required this.groupId,
    required this.userId,
    required this.word,
    required this.kind,
    this.canonicalItemId,
    this.source = 'manual_review',
  });

  final String id;
  final String groupId;
  final String userId;
  final String word;
  final String kind;
  final String? canonicalItemId;
  final String source;
}

/// The one place the app learns from what people do with their groceries.
///
/// Every correction, wherever it is made, is a row in the household's log
/// (`corrections`), written here and read by everyone: the newest one about a
/// word wins at once ([CanonicalResolverService], the add line, scans, receipts,
/// recipes), lines and purchases that already say the word follow it, and it
/// waits in the outbox like any other change, so it reaches the household
/// however long the phone was offline. What is taken back was never learned.
class LearningService {
  LearningService(this._db, {void Function()? onLocalWrite})
      : _onLocalWrite = onLocalWrite;

  final AppDatabase _db;
  final void Function()? _onLocalWrite;

  /// The outbox type of everything learned here ([GroceryRepository] sends
  /// it).
  static const outboxType = 'groceryLesson';

  static const _notNow = 'not-now';
  static const _staple = 'staple:';
  static const _noStaple = 'no-staple:';

  /// Whether picking a suggestion for [typed] says something the catalog does
  /// not already know. A fragment ("mi" before tapping Milk) or a near-spelling
  /// of one of [canonicalNames] is matched by spelling anyway, and saved as a
  /// household alias it would outrank every other "mi…" item from then on.
  static bool isLearnablePick(String typed, Iterable<String> canonicalNames) {
    final query = normaliseText(typed);
    if (query.length < 3) return false;
    for (final name in canonicalNames) {
      final normalized = normaliseText(name);
      if (normalized.isEmpty) continue;
      if (' $normalized'.contains(' $query') ||
          editDistance(query, normalized) <= 2) {
        return false;
      }
    }
    return true;
  }

  /// Whether renaming [from] to [to] corrects how a thing was written ("mlk"
  /// to "Milk") rather than swapping it for another ("Butter" to
  /// "Margarine"): the old word is a slip of the new one or short for it.
  static bool isRespelling(String from, String to) {
    final old = normaliseText(from), now = normaliseText(to);
    if (old.length < 3 ||
        old == now ||
        old.contains(' ') != now.contains(' ')) {
      return false;
    }
    if (old[0] != now[0]) return false;
    if (editDistance(old, now) <= (now.length < 6 ? 1 : 2)) return true;
    // Its letters in order: "mlk", "tmtn". Not a whole word of the new name.
    if (now.startsWith(old)) return false;
    var at = 0;
    for (var i = 0; i < now.length && at < old.length; i++) {
      if (now[i] == old[at]) at++;
    }
    return at == old.length && old.length * 2 >= now.length;
  }

  /// [word] means [canonicalItemId] in this household from now on. Null when
  /// it already said so.
  Future<Lesson?> wordMeans({
    required String groupId,
    required String userId,
    required String word,
    required String canonicalItemId,
    String source = 'manual_review',
  }) async {
    final text = normaliseText(word);
    if (text.isEmpty) return null;
    final newest = await _db.newestWordLesson(groupId: groupId, word: text);
    if (newest?.kind == 'alias' &&
        newest!.resolvedCanonicalItemId == canonicalItemId) {
      final alias = await _db.findAlias(groupId: groupId, aliasText: text);
      if (alias != null && alias.canonicalItemId == canonicalItemId) {
        await _db.incrementAliasWeight(alias.id);
        return null;
      }
    }
    return _teach(Lesson(
      id: _uuid.v4(),
      groupId: groupId,
      userId: userId,
      word: text,
      kind: 'alias',
      canonicalItemId: canonicalItemId,
      source: source,
    ));
  }

  /// [word] is not [canonicalItemId]; without one, it is no grocery at all.
  Future<Lesson?> wordIsNot({
    required String groupId,
    required String userId,
    required String word,
    String? canonicalItemId,
  }) async {
    final text = normaliseText(word);
    if (text.isEmpty) return null;
    return _teach(Lesson(
      id: _uuid.v4(),
      groupId: groupId,
      userId: userId,
      word: text,
      kind: 'reject',
      canonicalItemId: canonicalItemId,
    ));
  }

  /// The household does not need [canonicalItemId] now, though it was offered.
  Future<void> notNow({
    required String groupId,
    required String userId,
    required String canonicalItemId,
  }) =>
      _teach(Lesson(
        id: _uuid.v4(),
        groupId: groupId,
        userId: userId,
        word: _notNow,
        kind: 'canonical',
        canonicalItemId: canonicalItemId,
      ));

  /// When each thing offered was waved away, by anyone in the household.
  Future<Map<String, List<DateTime>>> wavedAway(String groupId) async {
    final out = <String, List<DateTime>>{};
    for (final row
        in await _db.householdNotes(groupId, prefix: _notNow).get()) {
      final id = row.resolvedCanonicalItemId;
      if (id != null) (out[id] ??= []).add(row.createdAt);
    }
    return out;
  }

  Stream<int> watchWavedAway(String groupId) => _db
      .householdNotes(groupId, prefix: _notNow)
      .watch()
      .map((notes) => notes.length)
      .distinct();

  /// The pantry staples the household buys after all, as the keys of
  /// `stapleLessonKey`.
  Future<Set<String>> staplesBought(String groupId) async {
    final notes = [
      ...await _db.householdNotes(groupId, prefix: _staple).get(),
      ...await _db.householdNotes(groupId, prefix: _noStaple).get(),
    ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final keys = <String>{};
    for (final note in notes) {
      note.rawText.startsWith(_staple)
          ? keys.add(note.rawText.substring(_staple.length))
          : keys.remove(note.rawText.substring(_noStaple.length));
    }
    return keys;
  }

  /// The household buys the staple [key], or with [bought] false does not.
  Future<void> staple({
    required String groupId,
    required String userId,
    required String key,
    required bool bought,
  }) =>
      _teach(Lesson(
        id: _uuid.v4(),
        groupId: groupId,
        userId: userId,
        word: '${bought ? _staple : _noStaple}$key',
        kind: 'canonical',
      ));

  /// Things moved to another aisle by hand.
  Future<void> aisles({
    required String groupId,
    required List<AisleFeedbackEntry> entries,
  }) async {
    if (entries.isEmpty) return;
    final now = clock.now();
    await _db.transaction(() async {
      await _db.upsertHouseholdStoreAisles([
        for (final e in entries)
          StoreAislesTableCompanion.insert(
            id: e.id,
            groupId: groupId,
            canonicalItemId: e.canonicalItemId,
            storeId: Value(e.storeId),
            aisle: Value(e.aisle),
            sortOrder: Value(e.sortOrder),
            confidence: const Value(1.0),
            createdAt: now,
            updatedAt: now,
          ),
      ]);
      final store = entries.first.storeId ?? '';
      // The order dragged last is the one to send.
      await _db.dropUnsentOutbox(
          type: outboxType, entityId: 'aisles:$groupId:$store');
      await _queue(
        entityId: 'aisles:$groupId:$store',
        payload: {
          'action': 'aisles',
          'group_id': groupId,
          'aisles': [
            for (final e in entries)
              {
                'canonical_item_id': apiCanonicalId(e.canonicalItemId),
                // A shipped layout's slug has no shopping location row, so
                // it travels as store_key.
                if (isApiUuid(e.storeId))
                  'store_id': e.storeId
                else if (e.storeId != null)
                  'store_key': e.storeId,
                'aisle': e.aisle,
                'sort_order': e.sortOrder,
              },
          ],
        },
      );
    });
    _onLocalWrite?.call();
  }

  /// Teaches [lesson] again: what taught it was undone and now redone.
  Future<Lesson?> again(Lesson lesson) => _teach(Lesson(
        id: _uuid.v4(),
        groupId: lesson.groupId,
        userId: lesson.userId,
        word: lesson.word,
        kind: lesson.kind,
        canonicalItemId: lesson.canonicalItemId,
        source: lesson.source,
      ));

  Future<Lesson?> _teach(Lesson lesson) async {
    await _db.transaction(() async {
      final (:groupId, :word, :kind) = (
        groupId: lesson.groupId,
        word: lesson.word,
        kind: lesson.kind,
      );
      final item = lesson.canonicalItemId;
      final undo = <String, dynamic>{};
      var purchases = const <String>[];
      if (kind != 'canonical') {
        final before = kind == 'alias'
            ? await _meaningOf(groupId, word, besides: item)
            : item;
        final to = kind == 'alias' ? item : null;
        if (before != null) {
          purchases = await _db.purchasesOfWord(
              groupId: groupId, word: word, item: before);
          await _db.relinkPurchases(purchases, to);
          if (kind == 'alias') undo['from'] = before;
          if (purchases.isNotEmpty) undo['purchases'] = purchases;
        }
        if (kind == 'alias' || item != null) {
          await _db.relinkLines(
            groupId: groupId,
            word: word,
            to: to,
            only: kind == 'alias' ? null : item,
          );
        }
      }
      final now = clock.now();
      await _db.insertCorrection(CorrectionsTableCompanion.insert(
        id: lesson.id,
        groupId: groupId,
        userId: Value(lesson.userId),
        kind: kind,
        rawText: Value(word),
        resolvedCanonicalItemId: Value(item),
        correctedValueJson: Value(undo.isEmpty ? null : jsonEncode(undo)),
        source: Value(lesson.source),
        createdAt: now,
        appliedAt: Value(now),
      ));
      if (kind != 'canonical') {
        await _db.projectWord(groupId: groupId, word: word);
      }
      final stub = await _stub(item);
      await _queue(entityId: lesson.id, payload: {
        'action': 'teach',
        'id': lesson.id,
        'group_id': groupId,
        'kind': kind,
        'word': word,
        if (undo['from'] case final String from) 'from': apiCanonicalId(from),
        if (purchases.isNotEmpty) 'purchases': purchases,
        if (stub != null) 'canonical_item': stub,
      });
    });
    _onLocalWrite?.call();
    return lesson;
  }

  /// What the household took [word] for until now, when that was something
  /// else than [besides].
  Future<String?> _meaningOf(
    String groupId,
    String word, {
    String? besides,
  }) async {
    final newest = await _db.newestWordLesson(groupId: groupId, word: word);
    final before = newest?.kind == 'alias'
        ? newest!.resolvedCanonicalItemId
        : await _db.itemOfWord(groupId: groupId, word: word);
    return before == besides ? null : before;
  }

  /// Whether [lesson] is still only this device's.
  Future<bool> isUnsent(Lesson lesson) async =>
      (await _db.getOutboxOpsByType(outboxType))
          .any((op) => op.entityId == lesson.id && !op.sent);

  /// Takes [lesson] back: what taught it was undone. Never sent, it is as if
  /// it had never been; sent, the household hears that it no longer holds.
  Future<void> takeBack(Lesson lesson) async {
    await _db.transaction(() async {
      final row = await _db.getCorrection(lesson.id);
      if (row == null) return;
      final value = _value(row);
      if (value['withdrawn'] == true) return;
      final from = value['from'] as String?;
      final purchases = [...?(value['purchases'] as List?)?.cast<String>()];
      final unsent =
          await _db.dropUnsentOutbox(type: outboxType, entityId: lesson.id);
      if (unsent > 0) {
        await _db.deleteCorrection(lesson.id);
      } else {
        await _db.upsertCorrections([
          row
              .copyWith(
                correctedValueJson:
                    Value(jsonEncode({...value, 'withdrawn': true})),
              )
              .toCompanion(false),
        ]);
        await _queue(entityId: lesson.id, payload: {
          'action': 'withdraw',
          'id': lesson.id,
          'group_id': lesson.groupId,
          'kind': lesson.kind,
          'word': lesson.word,
          // A server that cannot take a lesson back is taught the word anew.
          if (await _stub(from) case final stub?) 'from_item': stub,
          if (lesson.canonicalItemId case final id?)
            'canonical_item_id': apiCanonicalId(id),
        });
      }
      if (lesson.kind == 'canonical') return;
      await _db.projectWord(
          groupId: lesson.groupId, word: lesson.word, forget: true);
      final isAlias = lesson.kind == 'alias';
      await _db.relinkPurchases(
          purchases, isAlias ? from : lesson.canonicalItemId);
      if (isAlias) {
        await _db.relinkLines(
          groupId: lesson.groupId,
          word: lesson.word,
          only: lesson.canonicalItemId,
          to: from,
        );
      }
    });
    _onLocalWrite?.call();
  }

  /// An item as the server keeps it.
  Future<Map<String, dynamic>?> _stub(String? id) async {
    if (id == null) return null;
    final item = (await _db.getCanonicalItemsByIds([id])).firstOrNull;
    if (item == null) return null;
    return {
      'id': apiCanonicalId(item.id),
      'name_de': item.nameDe,
      'name_en': item.nameEn,
      'category': item.category,
      'default_unit': item.defaultUnit,
    };
  }

  static Map<String, dynamic> _value(CorrectionsTableData row) {
    final decoded = jsonDecode(row.correctedValueJson ?? '{}');
    return decoded is Map<String, dynamic> ? decoded : const {};
  }

  Future<void> _queue({
    required String entityId,
    required Map<String, dynamic> payload,
  }) =>
      _db.enqueueOutbox(
        id: _uuid.v4(),
        type: outboxType,
        payload: payload,
        idempotencyKey: 'lesson:${_uuid.v4()}',
        entityType: 'groceryLesson',
        entityId: entityId,
      );
}

/// What a change on a list taught, held by its undo step. The lesson is
/// learned beside the change, so an undo waits for it before taking it back.
class Taught {
  Taught(Future<Lesson?> lesson) : _lesson = _quietly(lesson);

  Future<Lesson?> _lesson;

  /// Learning is best effort: the change itself has already been made.
  static Future<Lesson?> _quietly(Future<Lesson?> lesson) =>
      lesson.catchError((Object _) => null);

  Future<void> undo(LearningService learning) async {
    final lesson = await _lesson;
    if (lesson != null) await learning.takeBack(lesson);
  }

  Future<void> redo(LearningService learning) async {
    final lesson = await _lesson;
    if (lesson != null) _lesson = _quietly(learning.again(lesson));
  }
}
