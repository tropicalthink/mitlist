import '../../storage/app_database.dart';
import '../../utils/item_glyph.dart' show foldItemWords;
import '../canonical_display.dart';
import '../household_prior_service.dart';
import '../words/words.dart';
import 'resolution/string_sim.dart';

/// What a line names in the household's grocery graph, and how sure that is.
class ResolveResult {
  final String? canonicalItemId;
  final String displayName;
  final double score; // 0–1
  final List<ResolveAlternative> alternatives;
  final double? autoThreshold;
  final double? reviewThreshold;

  /// The household itself said these words mean this.
  final bool taught;

  const ResolveResult({
    this.canonicalItemId,
    required this.displayName,
    required this.score,
    this.alternatives = const [],
    this.autoThreshold,
    this.reviewThreshold,
    this.taught = false,
  });
}

/// A ranked runner-up resolution the user can switch to in one tap.
class ResolveAlternative {
  final String canonicalItemId;
  final String displayName;

  const ResolveAlternative({
    required this.canonicalItemId,
    required this.displayName,
  });
}

/// How often the household bought each thing, read once for many lines.
class ResolutionContext {
  const ResolutionContext({this.purchaseCounts = const {}});

  final Map<String, int> purchaseCounts;
}

typedef _Bought = (CanonicalItemsTableData, Set<String>);

/// Which thing a line names: what the household said it means, then what the
/// household buys, then what the word list calls it. Only a name, whole or
/// with a slip in it, links; anything looser is offered for a person to pick.
class CanonicalResolverService {
  CanonicalResolverService(this._db,
      {Words? words, HouseholdPriorService? prior})
      : _words = words ?? Words.shipped,
        _prior = prior;

  final AppDatabase _db;
  final Words _words;
  final HouseholdPriorService? _prior;

  /// From this score on a line links by itself, and from the other it is
  /// shown as a likely reading.
  static const links = 0.85, offers = 0.5;

  /// What the household buys and how often, read once for many lines.
  Future<ResolutionContext> prepareContext(String groupId) async =>
      ResolutionContext(
          purchaseCounts: _prior == null
              ? await _db.getGroupPurchaseCountsForPrior(groupId: groupId)
              : (await _prior.baseContext(groupId)).lifetimeCounts);

  Future<ResolveResult> resolve(String raw, String groupId,
      {ResolutionContext? context}) async {
    final text = normaliseText(raw), folded = foldItemWords(raw);
    ResolveResult found(CanonicalItemsTableData item, double score,
            {bool taught = false,
            List<ResolveAlternative> others = const []}) =>
        ResolveResult(
          canonicalItemId: item.id,
          displayName: _shown(item),
          score: score,
          autoThreshold: links,
          reviewThreshold: offers,
          alternatives: others,
          taught: taught,
        );

    final lesson = await _db.newestWordLesson(groupId: groupId, word: text);
    final said = lesson?.resolvedCanonicalItemId;
    if (lesson?.kind == 'alias' && said != null) {
      if (await _db.getCanonicalItemById(said) case final item?) {
        return found(item, 1, taught: true);
      }
    }
    // "This is not that", or no grocery at all.
    final refused = lesson?.kind == 'reject' ? said : null;
    final notGrocery = lesson?.kind == 'reject' && said == null;

    final alias = await _db.findAlias(groupId: groupId, aliasText: text);
    if (alias != null && alias.canonicalItemId != refused && !notGrocery) {
      if (await _db.getCanonicalItemById(alias.canonicalItemId)
          case final item?) {
        return found(item, 0.98);
      }
    }

    context ??= await prepareContext(groupId);
    if (!identical(context, _theirs?.$1)) {
      _theirs = (context, _bought(context.purchaseCounts));
    }
    final theirs = [
      for (final (item, names) in await _theirs!.$2)
        if (item.id != refused) (item, names),
    ];
    if (folded.isNotEmpty && !notGrocery) {
      for (final (item, names) in theirs) {
        if (names.contains(folded)) return found(item, 0.96);
      }
    }

    var read = _words.read(raw, lang: groceryDisplayLang).thing;
    // "Ri" in a household that keeps buying rice.
    if (read == null && !notGrocery && folded.length > 1 && folded.length < 6) {
      final begun = [
        for (final (item, names) in theirs)
          if (names.any((name) => ' $name'.contains(' $folded'))) item,
      ];
      int times(int i) =>
          i < begun.length ? context!.purchaseCounts[begun[i].id] ?? 0 : 0;
      if (times(0) >= 2 && times(0) > times(1)) return found(begun.first, 0.9);
    }
    final others = [
      for (final match
          in _words.suggest(raw, lang: groceryDisplayLang, limit: 6))
        if (match.thing.id != refused && match.thing.id != read?.id)
          ResolveAlternative(
              canonicalItemId: match.thing.id,
              displayName: _capital(match.thing.name(groceryDisplayLang))),
    ];
    if (read != null && read.id != refused) {
      if (await _db.getCanonicalItemById(read.id) case final item?) {
        return found(item, notGrocery ? links - 0.01 : 0.92,
            others: others.take(3).toList());
      }
    }

    // A slip in the name of a thing of theirs that the list does not have.
    if (folded.length >= 5 && !notGrocery) {
      final most = folded.length >= 9 ? 2 : 1;
      for (final (item, names) in theirs) {
        if (names.any((n) =>
            n.length >= 5 &&
            n[0] == folded[0] &&
            editDistance(n, folded) <= most)) {
          return found(item, 0.88, others: others.take(3).toList());
        }
      }
    }

    if (others.isEmpty) {
      return ResolveResult(displayName: _capital(raw), score: 0);
    }
    return ResolveResult(
      canonicalItemId: others.first.canonicalItemId,
      displayName: others.first.displayName,
      score: 0.6,
      autoThreshold: links,
      reviewThreshold: offers,
      alternatives: others.skip(1).take(3).toList(),
    );
  }

  /// What the household buys, the most often first, with every name of each;
  /// the last one read, as the lines of one scan or list share it.
  (ResolutionContext, Future<List<_Bought>>)? _theirs;

  Future<List<_Bought>> _bought(Map<String, int> counts) async => [
        for (final item in await _db.getCanonicalItemsByIds(counts.keys))
          (item, _names(item)),
      ]..sort((a, b) => counts[b.$1.id]!.compareTo(counts[a.$1.id]!));

  /// Every name the item goes by, folded.
  Set<String> _names(CanonicalItemsTableData item) => {
        ..._words.list.namesOf(item.id),
        for (final name in [item.nameEn, item.nameDe, item.nameFr, item.nameEs])
          if (name.isNotEmpty) foldItemWords(name),
      };

  static String _shown(CanonicalItemsTableData item) =>
      _capital(canonicalDisplayName(item));

  static String _capital(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}
