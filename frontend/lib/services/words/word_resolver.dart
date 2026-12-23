import '../../storage/app_database.dart';
import '../../utils/item_glyph.dart' show foldItemWords;
import '../canonical_display.dart';
import '../household_prior_service.dart';
import '../scan/canonical_resolver_service.dart'
    show ResolveAlternative, ResolveResult;
import '../scan/resolution/resolution_features.dart' show ResolutionContext;
import '../scan/resolution/string_sim.dart';
import 'words.dart';

typedef _Bought = (CanonicalItemsTableData, Set<String>);

/// Which thing a line names: what the household said it means, then what the
/// household buys, then what the word list calls it. Only a name, whole or
/// with a slip in it, links; anything looser is offered for a person to pick.
class WordResolver {
  WordResolver(this._db, {Words? words, HouseholdPriorService? prior})
      : _words = words ?? Words.shipped,
        _prior = prior;

  final AppDatabase _db;
  final Words _words;
  final HouseholdPriorService? _prior;

  /// From this score on a line links by itself, and from the other it is
  /// shown as a likely reading.
  static const links = 0.85, offers = 0.5;

  /// What the household buys and how often, read once for many lines.
  Future<ResolutionContext> context(String groupId) async => ResolutionContext(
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

    context ??= await this.context(groupId);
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

    final read = _words.read(raw, lang: groceryDisplayLang).thing;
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
