import '../../models/list_models.dart';
import '../../utils/item_glyph.dart' show foldItemWords;
import '../restock_service.dart';
import 'everyday_groceries.dart';
import 'grocery_suggestion_service.dart';
import 'resolution/string_sim.dart';

enum HouseholdSuggestionSource {
  /// An item that is already on the list being composed — usually one that was
  /// checked off. Re-adding it restores it instead of creating a duplicate, so
  /// it is offered first.
  listItem,
  restock,

  /// What the household buys ([HouseholdRepertoire]), there in the frame of
  /// the keystroke like the everyday words.
  household,

  /// The words people write most ([everydayGroceries]): there in the frame of
  /// the keystroke, above the catalog's thousands of rarer things.
  everyday,
  catalog,
  bundled,
  product,
}

class HouseholdSuggestion {
  const HouseholdSuggestion({
    required this.name,
    required this.sources,
    this.canonicalItemId,
    this.category = '',
    this.unit = '',
    this.onListChecked = false,
    this.brand = false,
  });

  /// A brand, which shares [canonicalItemId] with the thing it is.
  final bool brand;

  final String? canonicalItemId;
  final String name;
  final String category;
  final String unit;
  final Set<HouseholdSuggestionSource> sources;

  /// Only meaningful when [isOnList]: the matching row is currently checked
  /// off, so adding this restores it rather than doing nothing.
  final bool onListChecked;

  /// This name already has a row on the list being composed.
  bool get isOnList => sources.contains(HouseholdSuggestionSource.listItem);
}

/// Owns cross-source identity reconciliation and ranking for the list composer.
/// Async source loading stays outside this class; callers progressively replace
/// source snapshots and read one stable, deduplicated candidate list.
class HouseholdSuggestionEngine {
  final Map<HouseholdSuggestionSource, List<_SourceSuggestion>> _sources = {};
  bool _emptyQuery = true;
  String? _query;

  /// Starts answering [query]. The same words asked again (the list finished
  /// loading, the catalog finished installing) keep what is shown until each
  /// source answers anew, so no line blinks out from under a finger. New
  /// words keep the catalog's lines that still fit them, for the same reason:
  /// the next letter narrows what is there instead of emptying it.
  void beginQuery(String query) {
    final normalized = normaliseText(query);
    if (normalized == _query) return;
    _query = normalized;
    _emptyQuery = normalized.isEmpty;
    final words = foldItemWords(normalized);
    _sources.removeWhere((source, _) =>
        words.isEmpty ||
        (source != HouseholdSuggestionSource.catalog &&
            source != HouseholdSuggestionSource.bundled));
    for (final source in _sources.keys.toList()) {
      _sources[source] = [
        for (final s in _sources[source]!)
          if (' ${foldItemWords(s.name)}'.contains(' $words') ||
              ' ${foldItemWords(s.matched)}'.contains(' $words'))
            s,
      ];
    }
  }

  /// The everyday words for the query, commonest first.
  void setEveryday(List<EverydayGrocery> words) {
    _sources[HouseholdSuggestionSource.everyday] = [
      for (final (i, word) in words.indexed)
        _SourceSuggestion(
          source: HouseholdSuggestionSource.everyday,
          sourceIndex: i,
          canonicalItemId: word.canonicalItemId,
          name: word.name,
          brand: word.brand,
        ),
    ];
  }

  /// The household's own things that match the query, likeliest first. Once
  /// this is set the catalog only adds lines under the ones already there: it
  /// answers after the keystroke, and a line must not move from under a
  /// finger or a glance.
  void setHousehold(List<GrocerySuggestion> suggestions) =>
      setGrocerySuggestions(HouseholdSuggestionSource.household, suggestions);

  void setGrocerySuggestions(
    HouseholdSuggestionSource source,
    List<GrocerySuggestion> suggestions,
  ) {
    assert(source != HouseholdSuggestionSource.product);
    _sources[source] = [
      for (var i = 0; i < suggestions.length; i++)
        _SourceSuggestion(
          source: source,
          sourceIndex: i,
          canonicalItemId: suggestions[i].canonicalItemId,
          name: suggestions[i].name,
          category: suggestions[i].category,
          unit: suggestions[i].unit,
          household: suggestions[i].household,
          matched: suggestions[i].matched,
          taught: suggestions[i].taught,
        ),
    ];
  }

  void setRestockSuggestions(List<RestockSuggestion> suggestions) {
    _sources[HouseholdSuggestionSource.restock] = [
      for (var i = 0; i < suggestions.length; i++)
        _SourceSuggestion(
          source: HouseholdSuggestionSource.restock,
          sourceIndex: i,
          canonicalItemId: suggestions[i].canonicalItemId,
          name: suggestions[i].name,
        ),
    ];
  }

  /// Rows already on the list being composed, most relevant first. Callers
  /// pass only rows matching the current query — an empty query has nothing to
  /// re-add.
  void setListItemSuggestions(List<ListItem> items) {
    _sources[HouseholdSuggestionSource.listItem] = [
      for (var i = 0; i < items.length; i++)
        _SourceSuggestion(
          source: HouseholdSuggestionSource.listItem,
          sourceIndex: i,
          canonicalItemId: items[i].canonicalItemId,
          name: items[i].name,
          unit: items[i].unit,
          checked: items[i].checked,
        ),
    ];
  }

  void setProducts(List<Product> products) {
    _sources[HouseholdSuggestionSource.product] = [
      for (var i = 0; i < products.length; i++)
        _SourceSuggestion(
          source: HouseholdSuggestionSource.product,
          sourceIndex: i,
          name: products[i].name,
          unit: products[i].unit,
        ),
    ];
  }

  List<HouseholdSuggestion> get suggestions {
    final merged = <_MergedSuggestion>[];
    final byCanonicalId = <String, _MergedSuggestion>{};
    final byName = <String, _MergedSuggestion>{};

    for (final source in const [
      HouseholdSuggestionSource.listItem,
      HouseholdSuggestionSource.restock,
      HouseholdSuggestionSource.household,
      HouseholdSuggestionSource.everyday,
      HouseholdSuggestionSource.catalog,
      HouseholdSuggestionSource.bundled,
      HouseholdSuggestionSource.product,
    ]) {
      for (final suggestion in _sources[source] ?? const []) {
        final normalizedName = normaliseText(suggestion.name);
        if (normalizedName.isEmpty) continue;
        var candidate = suggestion.canonicalItemId == null || suggestion.brand
            ? null
            : byCanonicalId[suggestion.canonicalItemId!];
        candidate ??= byName[normalizedName];
        // "Œuf" and "Œufs": the catalog has some things twice.
        if (candidate == null &&
            (source == HouseholdSuggestionSource.catalog ||
                source == HouseholdSuggestionSource.bundled)) {
          candidate = merged
              .where((m) =>
                  !m.brand &&
                  (m.indexes.containsKey(HouseholdSuggestionSource.everyday) ||
                      m.name[0] == suggestion.name[0]) &&
                  sameEverydayThing(m.name, suggestion.name))
              .firstOrNull;
        }
        if (candidate == null) {
          candidate = _MergedSuggestion.fromSource(suggestion);
          merged.add(candidate);
        } else {
          candidate.merge(suggestion);
        }
        byName[normalizedName] = candidate;
        final canonicalId = candidate.canonicalItemId;
        if (canonicalId != null && !suggestion.brand) {
          byCanonicalId[canonicalId] = candidate;
        }
      }
    }

    final typed = foldItemWords(_query ?? '');
    final ranks = {for (final m in merged) m: _rank(m, typed)};
    merged.sort((a, b) {
      final (rankA, indexA) = ranks[a]!;
      final (rankB, indexB) = ranks[b]!;
      if (rankA != rankB) return rankA.compareTo(rankB);
      if (indexA != indexB) return indexA.compareTo(indexB);
      return a.name.compareTo(b.name);
    });

    return merged
        .take(8)
        .map((candidate) => HouseholdSuggestion(
              canonicalItemId: candidate.canonicalItemId,
              name: candidate.name,
              category: candidate.category,
              unit: candidate.unit,
              onListChecked: candidate.onListChecked,
              brand: candidate.brand,
              sources: Set.unmodifiable(candidate.sources),
            ))
        .toList(growable: false);
  }

  /// Where [candidate] goes, and its place among those of the same rank (the
  /// order of the source that put it there).
  (int, int) _rank(_MergedSuggestion candidate, String typed) {
    final at = candidate.indexes;
    // A ticked row comes back with a tap: the likeliest thing of all. An open
    // one is worth a line once the words say which it is ("mil", not "m").
    final row = at[HouseholdSuggestionSource.listItem];
    if (row != null &&
        (candidate.onListChecked ||
            typed.length >= 3 ||
            foldItemWords(candidate.name) == typed)) {
      return (0, row);
    }
    if (row != null) return (6, row);
    if (at[HouseholdSuggestionSource.restock] case final i? when _emptyQuery) {
      return (1, i);
    }
    final household = at[HouseholdSuggestionSource.household];
    final everyday = at[HouseholdSuggestionSource.everyday];
    final catalog = at[HouseholdSuggestionSource.catalog];
    final named = typed.isNotEmpty && foldItemWords(candidate.name) == typed;
    // What the household said the word means, the word typed in full, then
    // what this household buys, then what everyone buys, then the rest of the
    // catalog.
    if (candidate.taught && household != null) return (2, -1);
    if (named && household != null) return (2, household);
    if (named && everyday != null) return (2, 100 + everyday);
    if (named && catalog != null) return (3, catalog);
    if (household != null) return (4, household);
    if (candidate.household &&
        catalog != null &&
        !_sources.containsKey(HouseholdSuggestionSource.household)) {
      return (4, 100 + catalog);
    }
    if (everyday != null) return (5, everyday);
    if (catalog != null) return (7, catalog);
    if (at[HouseholdSuggestionSource.bundled] case final i?) return (8, i);
    if (at[HouseholdSuggestionSource.product] case final i?) return (9, i);
    return (10, 0);
  }
}

class _SourceSuggestion {
  const _SourceSuggestion({
    required this.source,
    required this.sourceIndex,
    required this.name,
    this.canonicalItemId,
    this.category = '',
    this.unit = '',
    this.checked = false,
    this.household = false,
    this.brand = false,
    this.matched = '',
    this.taught = false,
  });

  final bool brand;

  /// [GrocerySuggestion.taught].
  final bool taught;

  /// [GrocerySuggestion.matched].
  final String matched;
  final HouseholdSuggestionSource source;
  final int sourceIndex;
  final String? canonicalItemId;
  final String name;
  final String category;
  final String unit;
  final bool checked;
  final bool household;
}

class _MergedSuggestion {
  _MergedSuggestion.fromSource(_SourceSuggestion source)
      : canonicalItemId = source.canonicalItemId,
        name = source.name,
        category = source.category,
        unit = source.unit,
        sources = {source.source},
        onListChecked = source.checked,
        household = source.household,
        brand = source.brand,
        taught = source.taught,
        indexes = {source.source: source.sourceIndex};

  String? canonicalItemId;
  String name;
  String category;
  String unit;
  bool onListChecked;

  /// The household has bought it.
  bool household;
  final bool brand;
  bool taught;
  final Set<HouseholdSuggestionSource> sources;

  /// Its best place in each source that has it.
  final Map<HouseholdSuggestionSource, int> indexes;

  void merge(_SourceSuggestion source) {
    canonicalItemId ??= source.canonicalItemId;
    if (category.isEmpty && source.category.isNotEmpty) {
      category = source.category;
    }
    if (unit.isEmpty && source.unit.isNotEmpty) unit = source.unit;
    onListChecked = onListChecked || source.checked;
    household = household || source.household;
    taught = taught || source.taught;
    sources.add(source.source);
    indexes.update(
      source.source,
      (i) => source.sourceIndex < i ? source.sourceIndex : i,
      ifAbsent: () => source.sourceIndex,
    );
  }
}
