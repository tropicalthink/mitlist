import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../storage/app_database.dart';
import '../../utils/item_glyph.dart' show foldItemWords;
import '../canonical_display.dart';
import '../household_prior_service.dart';
import '../words/word_layer.dart';
import '../words/word_list.dart' show kWordLanguages;
import '../words/words.dart';
import 'dutch_item_names.dart';
import 'everyday_groceries.dart' show everydayName;
import 'resolution/string_sim.dart';
import 'static_embedding_service.dart';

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

/// Local, offline autocomplete over the canonical grocery graph.
///
/// Retrieval is a bounded union of exact, prefix, fuzzy, and warm-semantic
/// candidates. One continuous scorer then combines lexical evidence with the
/// household's cached purchase prior; exact aliases and names are pinned first.
class GrocerySuggestionService {
  GrocerySuggestionService(
    this._db, {
    required HouseholdPriorService prior,
    StaticEmbeddingService? embedder,
  })  : _prior = prior,
        _embedder = embedder;

  final AppDatabase _db;
  final HouseholdPriorService _prior;
  final StaticEmbeddingService? _embedder;

  static const double _semanticFloor = 0.5;
  static const double _fuzzyFloor = 0.6;

  @visibleForTesting
  HouseholdPriorService get priorService => _prior;

  Future<List<GrocerySuggestion>> suggest(
    String query,
    String groupId, {
    required GrocerySuggestionContext suggestionContext,
    List<String> listContextIds = const [],
    int limit = 8,
  }) async {
    final q = normaliseText(query);
    if (q.isEmpty || limit <= 0) return const [];
    if (q.length == 1) {
      if (suggestionContext != GrocerySuggestionContext.shoppingList) {
        return const [];
      }
      return _suggestFromRepertoire(
        q,
        groupId,
        listContextIds: listContextIds,
        limit: limit,
      );
    }

    final priorContextFuture = suggestionContext.usesPrior
        ? _prior.baseContext(groupId)
        : Future<HouseholdPriorContext?>.value(null);
    if (kTinyWords) {
      return _suggestFromWords(q, groupId, await priorContextFuture,
          listContextIds: listContextIds, limit: limit);
    }

    Future<List<EmbedMatch>> semanticFuture = Future.value(const []);
    final embedder = _embedder;
    if (embedder != null) {
      if (embedder.isReady) {
        semanticFuture = embedder
            .nearest(q, topK: limit * 4)
            .catchError((_) => const <EmbedMatch>[]);
      } else {
        unawaited(embedder.warmUp());
      }
    }

    final results = await Future.wait<Object?>([
      _db.findAlias(groupId: groupId, aliasText: q),
      _db.searchAliasPrefix(groupId: groupId, query: q, limit: limit * 6),
      _db.searchAliasWordPrefix(
        groupId: groupId,
        query: q,
        limit: limit * 8,
      ),
      _db.getAliasFuzzyCandidates(
        groupId: groupId,
        query: q,
        maxCandidates: 400,
      ),
      semanticFuture,
      priorContextFuture,
      _db.newestWordLesson(groupId: groupId, word: q),
    ]);

    final exactAlias = results[0] as ItemAliasesTableData?;
    final prefixAliases = results[1] as List<ItemAliasesTableData>;
    final wordAliases = results[2] as List<ItemAliasesTableData>;
    final fuzzyAliases = results[3] as List<ItemAliasesTableData>;
    final semanticMatches = results[4] as List<EmbedMatch>;
    final priorContext = results[5] as HouseholdPriorContext?;
    final lesson = results[6] as CorrectionsTableData?;

    var nextIndex = 0;
    final candidates = <String, _CandidateEvidence>{};
    _CandidateEvidence candidate(String id) => candidates.putIfAbsent(
          id,
          () => _CandidateEvidence(id, nextIndex++),
        );

    void mergeAlias(ItemAliasesTableData alias) {
      final evidence = candidate(alias.canonicalItemId);
      final text = normaliseText(alias.aliasText);
      if (text.isEmpty) return;
      evidence.matchedAliases.add(text);
      // Dutch has no catalog names, only curated words: a matched one can
      // name the item for someone who typed Dutch ("havermelk").
      if (alias.lang == 'nl') evidence.dutchNames.add(text);
      if (alias.groupId != kGlobalGroupId ||
          alias.lang == groceryDisplayLang ||
          !_langs.contains(alias.lang)) {
        evidence.ownWords.add(text);
      }
      if (text == q) evidence.isExact = true;
      if (text.startsWith(q)) evidence.lexPrefix = 1;
      final similarity = stringSimilarity(q, text);
      if (similarity > evidence.lexSim) evidence.lexSim = similarity;
    }

    if (exactAlias != null) mergeAlias(exactAlias);
    for (final alias in prefixAliases) {
      mergeAlias(alias);
    }
    for (final alias in wordAliases) {
      mergeAlias(alias);
    }

    final bestFuzzy = <String, ({ItemAliasesTableData alias, double score})>{};
    for (final alias in fuzzyAliases) {
      final score = stringSimilarity(q, normaliseText(alias.aliasText));
      if (score < _fuzzyFloor) continue;
      final previous = bestFuzzy[alias.canonicalItemId];
      if (previous == null || score > previous.score) {
        bestFuzzy[alias.canonicalItemId] = (alias: alias, score: score);
      }
    }
    final fuzzyBest = bestFuzzy.values.toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    for (final match in fuzzyBest.take(limit * 8)) {
      mergeAlias(match.alias);
    }

    for (final (id, name) in dutchItemsFor(foldItemWords(q))) {
      final evidence = candidate(id), text = normaliseText(name);
      evidence.dutchNames.add(name);
      evidence.matchedAliases.add(text);
      if (text == q) evidence.isExact = true;
      if (text.startsWith(q)) evidence.lexPrefix = 1;
      final similarity = stringSimilarity(q, text);
      if (similarity > evidence.lexSim) evidence.lexSim = similarity;
    }

    for (final match in semanticMatches) {
      if (match.score < _semanticFloor) continue;
      final evidence = candidate(match.itemId);
      final score = match.score.clamp(0.0, 1.0);
      if (score > evidence.lexSemantic) evidence.lexSemantic = score;
    }

    // What the household said about these very words comes first, or not at
    // all.
    final taught = lesson?.resolvedCanonicalItemId;
    if (taught != null && lesson!.kind == 'alias') {
      candidate(taught)
        ..isExact = true
        ..isTaught = true
        ..matchedAliases.add(q);
    } else if (taught != null) {
      candidates.remove(taught);
    }

    if (candidates.isEmpty) return const [];
    final items = await _db.getCanonicalItemsByIds(candidates.keys);
    final itemsById = {for (final item in items) item.id: item};
    candidates.removeWhere((id, _) => !itemsById.containsKey(id));
    for (final entry in candidates.entries) {
      final item = itemsById[entry.key]!;
      for (final name in _canonicalNames(item)) {
        final normalized = normaliseText(name);
        if (normalized == q) {
          entry.value.isExact = true;
          entry.value.isNameExact = true;
        }
        if (normalized.startsWith(q)) entry.value.lexPrefix = 1;
        final similarity = stringSimilarity(q, normalized);
        if (similarity > entry.value.lexSim) {
          entry.value.lexSim = similarity;
        }
        if (similarity > entry.value.nameSim) {
          entry.value.nameSim = similarity;
        }
      }
    }

    return _rankCandidates(
      q,
      candidates.values,
      itemsById,
      priorContext: priorContext,
      listContextIds: listContextIds,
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
    required int limit,
  }) async {
    final folded = foldItemWords(q), lang = groceryDisplayLang;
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
    double likely(String id) => prior == null
        ? 0
        : _prior.priorOnlyScore(
            _prior.featuresFor(id, prior, listContextIds: listContextIds));
    final unknown = _prior.priorOnlyScore(const HouseholdPriorFeatures());
    bool begins(String name) => ' ${foldItemWords(name)}'.contains(' $folded');

    final whole = <GrocerySuggestion>[], bought = <GrocerySuggestion>[];
    final seen = <String>{if (refused != null) refused};
    for (final item in [...own]
      ..sort((a, b) => likely(b.id).compareTo(likely(a.id)))) {
      if (item.id == refused) continue;
      final names = {
        ...?words.list[item.id]?.names(lang),
        canonicalDisplayName(item),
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
  /// Something bought once, months ago, is left to the catalog.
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
      final name = everydayName(id, groceryDisplayLang) ??
          _ownNames(item, const []).firstOrNull ??
          _canonicalNames(item).firstOrNull;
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
    for (final item in items) {
      final prior =
          _prior.featuresFor(item.id, context, listContextIds: listContextIds);
      if (prior.familiarity < _stillBought) continue;
      final own = everydayName(item.id, groceryDisplayLang) ??
          _ownNames(item, const []).firstOrNull;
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

  Future<List<GrocerySuggestion>> _suggestFromRepertoire(
    String query,
    String groupId, {
    required List<String> listContextIds,
    required int limit,
  }) async {
    final context = await _prior.baseContext(groupId);
    if (context.repertoireIds.isEmpty) return const [];
    final items = await _db.getCanonicalItemsByIds(context.repertoireIds);
    final itemsById = {for (final item in items) item.id: item};
    var index = 0;
    final candidates = <_CandidateEvidence>[];
    for (final item in items) {
      final evidence = _CandidateEvidence(item.id, index++);
      for (final name in _canonicalNames(item)) {
        final normalized = normaliseText(name);
        if (!normalized.startsWith(query)) continue;
        evidence.lexPrefix = 1;
        evidence.lexSim = evidence.lexSim > stringSimilarity(query, normalized)
            ? evidence.lexSim
            : stringSimilarity(query, normalized);
        evidence.nameSim = evidence.lexSim;
        if (normalized == query) {
          evidence.isExact = true;
          evidence.isNameExact = true;
        }
      }
      if (evidence.lexPrefix > 0) candidates.add(evidence);
    }
    return _rankCandidates(
      query,
      candidates,
      itemsById,
      priorContext: context,
      listContextIds: listContextIds,
      limit: limit,
    );
  }

  List<GrocerySuggestion> _rankCandidates(
    String query,
    Iterable<_CandidateEvidence> candidates,
    Map<String, CanonicalItemsTableData> itemsById, {
    required HouseholdPriorContext? priorContext,
    required List<String> listContextIds,
    required int limit,
  }) {
    final foldedQuery = foldItemWords(query);
    final exact = <_ScoredSuggestion>[];
    final blended = <_ScoredSuggestion>[];
    // When the words name an item outright, the lines under it are its
    // lexical neighbours ("hafermilch" -> oat milk for coffee), not what the
    // embedder happens to put near the word: a word it knows only loosely
    // lands among unrelated things ("hafermilch" next to hemp seeds,
    // "leche de avena" next to lychee nectar). Things the household buys
    // still come along.
    final namesAnItem = candidates.any((e) => e.isExact);
    final unknownToHousehold =
        _prior.priorOnlyScore(const HouseholdPriorFeatures());
    for (final evidence in candidates) {
      final item = itemsById[evidence.canonicalItemId];
      if (item == null) continue;
      final onlySemantic = evidence.onlySemantic;
      final priorFeatures = priorContext == null
          ? const HouseholdPriorFeatures()
          : _prior.featuresFor(
              item.id,
              priorContext,
              listContextIds: listContextIds,
            );
      final score = _prior.scorer.score(GroceryRankingFeatures(
        lexPrefix: evidence.lexPrefix,
        lexSim: evidence.lexSim,
        lexSemantic: evidence.lexSemantic,
        prior: priorFeatures,
      ));
      final ranked = _ScoredSuggestion(
        item: item,
        evidence: evidence,
        score: score,
        priorScore: _prior.priorOnlyScore(priorFeatures),
      );
      if (namesAnItem &&
          onlySemantic &&
          ranked.priorScore <= unknownToHousehold) {
        continue;
      }
      (evidence.isExact ? exact : blended).add(ranked);
    }

    int stableTie(_ScoredSuggestion a, _ScoredSuggestion b) {
      final indexOrder = a.evidence.firstSeen.compareTo(b.evidence.firstSeen);
      return indexOrder != 0 ? indexOrder : a.item.id.compareTo(b.item.id);
    }

    // Seed aliases collide heavily ("sugar" is also an alias of sugar apple,
    // "rice" of rice pudding), so "exact" alone says little. The household's
    // own history decides first; without one, the item whose own name was
    // typed leads, then the closest name.
    exact.sort((a, b) {
      if (a.evidence.isTaught != b.evidence.isTaught) {
        return a.evidence.isTaught ? -1 : 1;
      }
      final priorOrder = b.priorScore.compareTo(a.priorScore);
      if (priorOrder != 0) return priorOrder;
      if (a.evidence.isNameExact != b.evidence.isNameExact) {
        return a.evidence.isNameExact ? -1 : 1;
      }
      final nameOrder = b.evidence.nameSim.compareTo(a.evidence.nameSim);
      return nameOrder != 0 ? nameOrder : stableTie(a, b);
    });
    blended.sort((a, b) {
      final scoreOrder = b.score.compareTo(a.score);
      return scoreOrder != 0 ? scoreOrder : stableTie(a, b);
    });
    if (exact.isEmpty && blended.isEmpty) return const [];
    // Every line is named in the reader's language, whichever was typed: an
    // item with no name in it is left out, unless the household buys it.
    //
    // A word begun ("bro") is read in the reader's language first: things
    // whose own name goes on that way lead, then those another language's
    // name found ("milc" is Milch, so Milk). Bought things keep their place.
    // What a loose alias or a slip brought in ("Minced beef" for "milc") is
    // for when nothing came closer; a synonym always is close.
    bool goesOn(String name) =>
        ' ${foldItemWords(name)}'.contains(' $foldedQuery');
    final reads = <_ScoredSuggestion>[], translated = <_ScoredSuggestion>[];
    final far = <_ScoredSuggestion>[];
    for (final s in [...exact, ...blended]) {
      s.names = _ownNames(s.item, s.evidence.dutchNames);
      if (!s.names.any(goesOn)) {
        s.matched = _otherNames(s.item, s.evidence.dutchNames)
                .where(goesOn)
                .firstOrNull ??
            '';
      }
      if (s.evidence.isExact) continue;
      if (s.priorScore > unknownToHousehold || s.names.any(goesOn)) {
        reads.add(s);
      } else {
        (s.matched.isNotEmpty ? translated : far).add(s);
      }
    }
    // Three letters of another language say little while the reader's own
    // words go on that way.
    if (foldedQuery.length < 4 && (exact.isNotEmpty || reads.isNotEmpty)) {
      translated.removeWhere((s) => foldItemWords(s.matched) != foldedQuery);
    }
    final near = exact.isNotEmpty || reads.isNotEmpty || translated.isNotEmpty;
    bool close(_ScoredSuggestion s) =>
        s.evidence.onlySemantic ||
        s.names.any((name) => _oneSlip(foldedQuery, name)) ||
        s.evidence.ownWords.any((word) =>
            goesOn(word) &&
            !s.names
                .any((name) => editDistance(word, normaliseText(name)) <= 2));
    final shown = <GrocerySuggestion>[];
    for (final entry in [
      ...exact,
      ...reads,
      ...translated,
      ...far.where((s) => !near || close(s)),
    ]) {
      if (shown.length == limit) break;
      final own = entry.names;
      if (own.isEmpty &&
          entry.priorScore <= unknownToHousehold &&
          !entry.evidence.isTaught) {
        continue;
      }
      shown.add(GrocerySuggestion(
        canonicalItemId: entry.item.id,
        name: _cap(own.isEmpty
            ? _closest(query, [..._canonicalNames(entry.item)]) ?? entry.item.id
            : entry.matched.isNotEmpty
                ? own.first
                : _closest(query, own) ?? own.first),
        category: entry.item.category,
        unit: entry.item.defaultUnit,
        household: entry.priorScore > unknownToHousehold,
        matched: entry.matched,
      ));
    }
    return List.unmodifiable(shown);
  }

  /// Whether a word of [name] is [query] but for one letter; short words are
  /// all one letter from another.
  static bool _oneSlip(String query, String name) =>
      query.length >= 5 &&
      foldItemWords(name)
          .split(' ')
          .any((word) => editDistance(query, word) <= 1);

  static const _langs = {'en', 'de', 'fr', 'es', 'nl'};

  static Iterable<String> _canonicalNames(CanonicalItemsTableData item) sync* {
    for (final name in [item.nameEn, item.nameDe, item.nameFr, item.nameEs]) {
      if (name.isNotEmpty) yield name;
    }
  }

  /// The item's names in the reader's language: the catalog's, and for Dutch,
  /// which the catalog does not name, the app's own ([kDutchItemNames]) and the
  /// curated words that matched ([dutch]).
  static List<String> _ownNames(
    CanonicalItemsTableData item,
    Iterable<String> dutch,
  ) =>
      [
        ...switch (groceryDisplayLang) {
          'en' => [item.nameEn],
          'de' => [item.nameDe],
          'fr' => [item.nameFr],
          'es' => [item.nameEs],
          'nl' => [
              everydayName(item.id, 'nl') ?? '',
              kDutchItemNames[item.id] ?? '',
              ...dutch,
            ],
          _ => _canonicalNames(item),
        }
            .where((name) => name.isNotEmpty),
      ];

  /// Its names in the other languages, as far as they are known.
  static Iterable<String> _otherNames(
    CanonicalItemsTableData item,
    Iterable<String> dutch,
  ) =>
      [
        if (groceryDisplayLang != 'en') item.nameEn,
        if (groceryDisplayLang != 'de') item.nameDe,
        if (groceryDisplayLang != 'fr') item.nameFr,
        if (groceryDisplayLang != 'es') item.nameEs,
        if (groceryDisplayLang != 'nl') ...dutch,
      ];

  static int _distance(String query, String name) {
    final text = normaliseText(name);
    return text.startsWith(query) || query.startsWith(text)
        ? 0
        : editDistance(query, text);
  }

  /// The name closest to the words typed; the first on a tie.
  static String? _closest(String query, List<String> names) {
    String? best;
    var bestScore = 1 << 30;
    for (final name in names) {
      final score = _distance(query, name);
      if (score < bestScore) {
        bestScore = score;
        best = name;
      }
    }
    return best;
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

class _CandidateEvidence {
  _CandidateEvidence(this.canonicalItemId, this.firstSeen);

  final String canonicalItemId;
  final int firstSeen;
  final Set<String> matchedAliases = {};

  /// The household corrected these very words to this item.
  bool isTaught = false;
  final Set<String> dutchNames = {};

  /// Matched words that are the reader's: aliases in their language, and what
  /// the household calls it.
  final Set<String> ownWords = {};

  /// Near it only in meaning.
  bool get onlySemantic =>
      matchedAliases.isEmpty &&
      lexPrefix == 0 &&
      nameSim < GrocerySuggestionService._fuzzyFloor;

  double lexPrefix = 0;
  double lexSim = 0;
  double lexSemantic = 0;
  bool isExact = false;

  /// The query equals one of the item's own canonical names, not an alias.
  bool isNameExact = false;

  /// Best similarity of the query to the item's own canonical names.
  double nameSim = 0;
}

class _ScoredSuggestion {
  _ScoredSuggestion({
    required this.item,
    required this.evidence,
    required this.score,
    required this.priorScore,
  });

  final CanonicalItemsTableData item;
  final _CandidateEvidence evidence;
  final double score;
  final double priorScore;

  /// What it is called in the reader's language.
  List<String> names = const [];

  /// [GrocerySuggestion.matched].
  String matched = '';
}
