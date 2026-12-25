import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../storage/app_database.dart';
import '../../utils/item_glyph.dart' show foldItemWords;
import '../canonical_display.dart';
import '../household_prior_service.dart';
import '../words/word_list.dart' show kWordLanguages;
import '../words/words.dart';
import 'everyday_groceries.dart' show everydayName;
import 'resolution/string_sim.dart';

enum GrocerySuggestionContext {
  shoppingList,
  nonShoppingList,
  recipe,
  product,
  choreSupply,
}

extension on GrocerySuggestionContext {
  bool get usesPrior => this != GrocerySuggestionContext.nonShoppingList;
}

/// A canonical grocery item surfaced as a typed-entry autocomplete suggestion.
class GrocerySuggestion {
  final String canonicalItemId;
  final String name;
  final String category;
  final String unit;

  const GrocerySuggestion({
    required this.canonicalItemId,
    required this.name,
    required this.category,
    required this.unit,
    this.household = false,
    this.matched = '',
    this.taught = false,
  });

  /// Its name in another language, when that is what the words begin: "milch"
  /// finds Milk in an English app.
  final String matched;

  /// The name that was begun, in whatever language that is.
  String get inTheirWords =>
      matched.isEmpty ? name : matched[0].toUpperCase() + matched.substring(1);

  /// The household has bought it.
  final bool household;

  /// The household said the typed words mean this.
  final bool taught;
}

/// What a household buys, the likeliest for the list now first: read once,
/// then matched without the database, so it answers in the frame of a
/// keystroke.
class HouseholdRepertoire {
  HouseholdRepertoire(this._items, {this.taught = const {}});

  final List<(GrocerySuggestion, List<String>)> _items;

  /// What the household said a word (folded) means.
  final Map<String, GrocerySuggestion> taught;

  /// What the household said [query] means, then the bought things a word of
  /// whose name it begins, those that start with it before those that go on
  /// with it.
  List<GrocerySuggestion> matching(String query, {int limit = 4}) {
    final q = foldItemWords(query);
    if (q.isEmpty) return const [];
    final starts = <GrocerySuggestion>[], within = <GrocerySuggestion>[];
    for (final (item, names) in _items) {
      if (names.any((name) => name.startsWith(q))) {
        starts.add(item);
      } else if (q.length > 1 && names.any((name) => name.contains(' $q'))) {
        within.add(item);
      }
    }
    final said = taught[q];
    return [
      if (said != null) said,
      for (final s in starts.followedBy(within))
        if (s.canonicalItemId != said?.canonicalItemId) s,
    ].take(limit).toList(growable: false);
  }
}

/// Local, offline autocomplete: what the household said and buys, then the word
/// list.
class GrocerySuggestionService {
  GrocerySuggestionService(this._db, {required HouseholdPriorService prior})
      : _prior = prior;

  final AppDatabase _db;
  final HouseholdPriorService _prior;

  @visibleForTesting
  HouseholdPriorService get priorService => _prior;

  Future<List<GrocerySuggestion>> suggest(
    String query,
    String groupId, {
    required GrocerySuggestionContext suggestionContext,
    List<String> listContextIds = const [],
    String? lang,
    int limit = 8,
  }) async {
    final q = normaliseText(query);
    if (q.isEmpty || limit <= 0) return const [];
    if (q.length == 1) {
      if (suggestionContext != GrocerySuggestionContext.shoppingList) {
        return const [];
      }
      final own = await repertoire(groupId, listContextIds: listContextIds);
      return own.matching(q, limit: limit);
    }
    return _suggestFromWords(
      q,
      groupId,
      suggestionContext.usesPrior ? await _prior.baseContext(groupId) : null,
      listContextIds: listContextIds,
      lang: lang ?? groceryDisplayLang,
      limit: limit,
    );
  }

  /// What [q] begins: the thing it names in full before those whose name goes
  /// on that way; in each, what the household said the words mean, what it
  /// buys, the likeliest first, then the commonest.
  Future<List<GrocerySuggestion>> _suggestFromWords(
    String q,
    String groupId,
    HouseholdPriorContext? prior, {
    required List<String> listContextIds,
    required String lang,
    required int limit,
  }) async {
    final folded = foldItemWords(q);
    if (folded.isEmpty) return const [];
    final words = Words.shipped;
    final (lesson, aliases) = await (
      _db.newestWordLesson(groupId: groupId, word: q),
      _db.searchAliasPrefix(groupId: groupId, query: q),
    ).wait;
    final said = lesson?.resolvedCanonicalItemId;
    final taught = lesson?.kind == 'alias' ? said : null;
    final refused = lesson?.kind == 'reject' ? said : null;

    // Its own words for things, and all it buys, whatever the list offers.
    final own = await _db.getCanonicalItemsByIds({
      if (taught != null) taught,
      for (final alias in aliases) alias.canonicalItemId,
      ...?prior?.repertoireIds,
    });
    final aliased = {for (final a in aliases) a.canonicalItemId};
    final inFullAlias = {
      for (final a in aliases)
        if (foldItemWords(a.aliasText) == folded) a.canonicalItemId,
    };
    // Asked many times over by the sort below: worked out once per thing.
    final onList = listContextIds.toSet();
    final likelihood = <String, double>{};
    double likely(String id) => prior == null
        ? 0
        : likelihood[id] ??= _prior.priorOnlyScore(
            _prior.featuresFor(id, prior, listContextIds: onList));
    final unknown = _prior.priorOnlyScore(const HouseholdPriorFeatures());
    bool begins(String name) => ' ${foldItemWords(name)}'.contains(' $folded');

    final whole = <GrocerySuggestion>[], bought = <GrocerySuggestion>[];
    final seen = <String>{if (refused != null) refused};
    for (final item in [...own]
      ..sort((a, b) => likely(b.id).compareTo(likely(a.id)))) {
      if (item.id == refused) continue;
      final names = {
        ...?words.list[item.id]?.names(lang),
        canonicalDisplayName(item, lang: lang),
      };
      final mine = names.where(begins).firstOrNull;
      final other = mine != null
          ? null
          : {
              for (final l in kWordLanguages) ...?words.list[item.id]?.names(l),
              ..._canonicalNames(item),
            }.where(begins).firstOrNull;
      final isTaught = item.id == taught;
      if (!isTaught &&
          mine == null &&
          other == null &&
          !aliased.contains(item.id)) {
        continue;
      }
      final suggestion = GrocerySuggestion(
        canonicalItemId: item.id,
        name: _cap(mine ?? names.first),
        category: item.category,
        unit: item.defaultUnit,
        household: likely(item.id) > unknown,
        matched: mine == null ? other ?? '' : '',
        taught: isTaught,
      );
      final inFull = inFullAlias.contains(item.id) ||
          foldItemWords(mine ?? other ?? '') == folded;
      if (isTaught) {
        whole.insert(0, suggestion);
      } else {
        (inFull ? whole : bought).add(suggestion);
      }
      seen.add(item.id);
    }

    final listed = words.suggest(q, lang: lang, limit: limit + seen.length);
    final common = <GrocerySuggestion>[];
    for (final match in listed) {
      if (match.thing.names(lang).isEmpty || !seen.add(match.thing.id)) {
        continue;
      }
      final suggestion = GrocerySuggestion(
        canonicalItemId: match.thing.id,
        name: _cap(match.brand ? match.thing.name(lang) : match.name),
        category: match.thing.category,
        unit: '',
        matched: match.said == match.name ? '' : match.said,
      );
      (words.list.names(match.thing, folded) ? whole : common).add(suggestion);
    }
    final named = words.list.named(q, lang);
    if (named != null && named.names(lang).isNotEmpty && seen.add(named.id)) {
      whole.add(GrocerySuggestion(
        canonicalItemId: named.id,
        name: _cap(named.name(lang)),
        category: named.category,
        unit: '',
      ));
    }
    return [...whole, ...bought, ...common].take(limit).toList(growable: false);
  }

  /// Everything [groupId] still buys, for [HouseholdRepertoire.matching].
  /// Something bought once, months ago, is left to the word list.
  Future<HouseholdRepertoire> repertoire(
    String groupId, {
    List<String> listContextIds = const [],
  }) async {
    final context = await _prior.baseContext(groupId);
    final words = await _db.taughtWords(groupId);
    if (context.repertoireIds.isEmpty && words.isEmpty) {
      return HouseholdRepertoire(const []);
    }
    final items = await _db
        .getCanonicalItemsByIds({...context.repertoireIds, ...words.values});
    GrocerySuggestion? means(String id) {
      final item = items.where((i) => i.id == id).firstOrNull;
      if (item == null) return null;
      final name = _ownName(item) ?? _canonicalNames(item).firstOrNull;
      if (name == null) return null;
      return GrocerySuggestion(
        canonicalItemId: id,
        name: _cap(name),
        category: item.category,
        unit: item.defaultUnit,
        household: true,
        taught: true,
      );
    }

    final scored = <(double, GrocerySuggestion, List<String>)>[];
    final onList = listContextIds.toSet();
    for (final item in items) {
      final prior =
          _prior.featuresFor(item.id, context, listContextIds: onList);
      if (prior.familiarity < _stillBought) continue;
      final own = _ownName(item);
      final names = [..._canonicalNames(item)];
      final name = own ?? names.firstOrNull;
      if (name == null) continue;
      scored.add((
        _prior.priorOnlyScore(prior),
        GrocerySuggestion(
          canonicalItemId: item.id,
          name: _cap(name),
          category: item.category,
          unit: item.defaultUnit,
          household: true,
        ),
        // In the reader's words; in any language for a thing with none.
        [
          for (final n in own == null ? names : [own]) foldItemWords(n)
        ],
      ));
    }
    scored.sort((a, b) {
      final order = b.$1.compareTo(a.$1);
      return order != 0 ? order : a.$2.name.compareTo(b.$2.name);
    });
    return HouseholdRepertoire(
      [for (final (_, s, names) in scored) (s, names)],
      taught: {
        for (final MapEntry(key: word, value: id) in words.entries)
          if (means(id) case final said?) foldItemWords(word): said,
      },
    );
  }

  /// Bought in the last three months or so, or often before that.
  static const double _stillBought = 0.18;

  static Iterable<String> _canonicalNames(CanonicalItemsTableData item) sync* {
    for (final name in [item.nameEn, item.nameDe, item.nameFr, item.nameEs]) {
      if (name.isNotEmpty) yield name;
    }
  }

  /// Its name in the reader's language: the word list's, else the row's (which
  /// has no Dutch); null for a thing with none.
  static String? _ownName(CanonicalItemsTableData item) {
    final name = everydayName(item.id, groceryDisplayLang) ??
        switch (groceryDisplayLang) {
          'en' => item.nameEn,
          'de' => item.nameDe,
          'fr' => item.nameFr,
          'es' => item.nameEs,
          _ => '',
        };
    return name.isEmpty ? null : name;
  }

  static String _cap(String value) =>
      value.isEmpty ? value : value[0].toUpperCase() + value.substring(1);

  static String labelForSelection(String typed, String canonicalName) {
    final value = typed.trim();
    if (value.isEmpty) return canonicalName;
    final normalizedTyped = value.toLowerCase();
    final normalizedCanonical = canonicalName.toLowerCase();
    if (normalizedTyped == normalizedCanonical) return canonicalName;
    if (normalizedCanonical.startsWith(normalizedTyped)) return canonicalName;
    final distance = editDistance(normalizedTyped, normalizedCanonical);
    final maxLength = normalizedTyped.length > normalizedCanonical.length
        ? normalizedTyped.length
        : normalizedCanonical.length;
    if (distance <= (maxLength <= 5 ? 1 : 2)) return canonicalName;
    return _cap(value);
  }
}
