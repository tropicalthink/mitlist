import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../storage/app_database.dart';
import '../../utils/item_glyph.dart' show foldItemWords;
import '../canonical_display.dart';
import '../household_prior_service.dart';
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
  });

  /// The household has bought it.
  final bool household;
}

/// What a household buys, the likeliest for the list now first: read once,
/// then matched without the database, so it answers in the frame of a
/// keystroke.
class HouseholdRepertoire {
  HouseholdRepertoire(this._items);

  final List<(GrocerySuggestion, List<String>)> _items;

  /// The bought things a word of whose name [query] begins, those that start
  /// with it before those that go on with it.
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
    return [...starts, ...within].take(limit).toList(growable: false);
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
    ]);

    final exactAlias = results[0] as ItemAliasesTableData?;
    final prefixAliases = results[1] as List<ItemAliasesTableData>;
    final wordAliases = results[2] as List<ItemAliasesTableData>;
    final fuzzyAliases = results[3] as List<ItemAliasesTableData>;
    final semanticMatches = results[4] as List<EmbedMatch>;
    final priorContext = results[5] as HouseholdPriorContext?;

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

    for (final match in semanticMatches) {
      if (match.score < _semanticFloor) continue;
      final evidence = candidate(match.itemId);
      final score = match.score.clamp(0.0, 1.0);
      if (score > evidence.lexSemantic) evidence.lexSemantic = score;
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

  /// Everything [groupId] still buys, for [HouseholdRepertoire.matching].
  /// Something bought once, months ago, is left to the catalog.
  Future<HouseholdRepertoire> repertoire(
    String groupId, {
    List<String> listContextIds = const [],
  }) async {
    final context = await _prior.baseContext(groupId);
    if (context.repertoireIds.isEmpty) return HouseholdRepertoire(const []);
    final items = await _db.getCanonicalItemsByIds(context.repertoireIds);
    final scored = <(double, GrocerySuggestion, List<String>)>[];
    for (final item in items) {
      final prior =
          _prior.featuresFor(item.id, context, listContextIds: listContextIds);
      if (prior.familiarity < _stillBought) continue;
      final own = everydayName(item.id, groceryDisplayLang) ??
          _namesIn(groceryDisplayLang, item, const []).firstOrNull;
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
        [for (final (_, s, names) in scored) (s, names)]);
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
      final onlySemantic = evidence.matchedAliases.isEmpty &&
          evidence.lexPrefix == 0 &&
          evidence.nameSim < _fuzzyFloor;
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
    // A word begun ("bro") is read in the reader's language first: things
    // whose own name goes on that way lead, the ones another language's word
    // or a loose alias brought in ("Brocha de maquillaje") follow. Bought
    // things keep their place.
    bool readsOn(_ScoredSuggestion s) =>
        s.priorScore > unknownToHousehold ||
        _namesIn(groceryDisplayLang, s.item, s.evidence.dutchNames)
            .any((name) => ' ${foldItemWords(name)}'.contains(' $foldedQuery'));
    final ordered = [
      ...exact,
      ...blended.where(readsOn),
      ...blended.where((s) => !readsOn(s)),
    ];
    // Every line is named in the language of the words typed, read off the
    // first line ("havermelk" is Dutch, "milch" German on an English phone),
    // else the reader's. Under the first, an item with no name in either
    // would show in another language (French "lait d'avoine" offering Hay
    // Milk and Condensed Milk): a shorter list reads better, unless the
    // household buys it.
    final typed = _typedLanguage(ordered.first, query);
    final shown = <GrocerySuggestion>[];
    for (final entry in ordered) {
      if (shown.length == limit) break;
      final dutch = entry.evidence.dutchNames;
      var own = _namesIn(typed, entry.item, dutch);
      if (own.isEmpty) own = _namesIn(groceryDisplayLang, entry.item, dutch);
      if (shown.isNotEmpty &&
          own.isEmpty &&
          entry.priorScore <= unknownToHousehold) {
        continue;
      }
      shown.add(GrocerySuggestion(
        canonicalItemId: entry.item.id,
        name: _cap(_closest(
              query,
              own.isNotEmpty ? own : _namesIn(null, entry.item, dutch),
            ) ??
            entry.item.id),
        category: entry.item.category,
        unit: entry.item.defaultUnit,
        household: entry.priorScore > unknownToHousehold,
      ));
    }
    return List.unmodifiable(shown);
  }

  static Iterable<String> _canonicalNames(CanonicalItemsTableData item) sync* {
    for (final name in [item.nameEn, item.nameDe, item.nameFr, item.nameEs]) {
      if (name.isNotEmpty) yield name;
    }
  }

  /// The item's names in [lang]: the catalog's, and for Dutch, which the
  /// catalog does not name, the curated words that matched. Every language's
  /// when [lang] is null, English first.
  static List<String> _namesIn(
    String? lang,
    CanonicalItemsTableData item,
    Iterable<String> dutch,
  ) {
    final names = switch (lang) {
      'en' => [item.nameEn],
      'de' => [item.nameDe],
      'fr' => [item.nameFr],
      'es' => [item.nameEs],
      'nl' => [...dutch],
      null => [item.nameEn, item.nameDe, item.nameFr, item.nameEs, ...dutch],
      _ => const <String>[],
    };
    return [
      for (final name in names)
        if (name.isNotEmpty) name
    ];
  }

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

  /// The language the words were typed in, read off the item they name: one
  /// of its names said exactly, else one they start, the reader's language
  /// first on a tie; the reader's when none fits (a typo).
  static String _typedLanguage(_ScoredSuggestion first, String query) {
    const langs = ['en', 'de', 'fr', 'es', 'nl'];
    final order = [
      groceryDisplayLang,
      ...langs.where((l) => l != groceryDisplayLang)
    ];
    final dutch = first.evidence.dutchNames;
    String? started;
    for (final lang in order) {
      for (final name in _namesIn(lang, first.item, dutch)) {
        if (normaliseText(name) == query) return lang;
        if (started == null && _distance(query, name) == 0) started = lang;
      }
    }
    return started ?? groceryDisplayLang;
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
  final Set<String> dutchNames = {};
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
  const _ScoredSuggestion({
    required this.item,
    required this.evidence,
    required this.score,
    required this.priorScore,
  });

  final CanonicalItemsTableData item;
  final _CandidateEvidence evidence;
  final double score;
  final double priorScore;
}
