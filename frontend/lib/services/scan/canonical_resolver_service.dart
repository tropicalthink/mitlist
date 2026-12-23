import '../../storage/app_database.dart';
import '../../utils/item_glyph.dart' show foldItemWords;
import '../canonical_display.dart';
import '../household_prior_service.dart';
import '../words/word_list.dart' show WordList, kWordLanguages;
import '../words/words.dart';
import 'resolution/string_sim.dart';
import 'resolve_result.dart';

export 'resolve_result.dart';

/// How often the household bought each thing, read once for many lines.
class ResolutionContext {
  const ResolutionContext({this.purchaseCounts = const {}, this.lang});

  final Map<String, int> purchaseCounts;

  /// The language the lines are in, where that is known; else the app's.
  final String? lang;

  /// The same for [lines] that belong together, as those of one photo do.
  ResolutionContext forLines(Iterable<String> lines) => ResolutionContext(
      purchaseCounts: purchaseCounts,
      lang: WordList.shipped.languageOf(lines, groceryDisplayLang));
}

typedef _Bought = (CanonicalItemsTableData, Set<String>);

/// Which thing a line names: what the household said it means, then what the
/// household buys, then what the word list calls it. Only a name, whole or
/// with a slip in it, links; anything looser is offered for a person to pick.
///
/// The link gives the line its picture and its aisle, never another word: what
/// is shown is what was written, in the language it was written in, with a slip
/// in the spelling put right.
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
    context ??= await prepareContext(groupId);
    final lang = context.lang ?? groceryDisplayLang;
    // A single line may be in another language than the rest.
    final own = _words.list.languageOf([raw], lang);
    ResolveResult found(CanonicalItemsTableData item, double score,
            {bool taught = false,
            bool misread = false,
            List<ResolveAlternative> others = const []}) =>
        ResolveResult(
          canonicalItemId: item.id,
          displayName: _written(raw, item, own, misread: misread),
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
        // A word they use themselves is theirs; any other was read wrong once.
        final theirs = await _db.hasListLine(groupId: groupId, name: raw);
        return found(item, 1, taught: true, misread: !theirs);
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

    var read = _words.read(raw, lang: lang).thing;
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
      for (final match in _words.suggest(raw, lang: own, limit: 6))
        if (match.thing.id != refused && match.thing.id != read?.id)
          ResolveAlternative(
              canonicalItemId: match.thing.id,
              displayName: _capital(match.thing.name(own))),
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
        for (final name in _rowNames(item)) foldItemWords(name),
      };

  /// [raw] as it goes on the list: itself, or the name of [item] it is but for
  /// a slip, [lang]'s first. Where it was [misread] before, the item's name stands.
  String _written(String raw, CanonicalItemsTableData item, String lang,
      {required bool misread}) {
    final folded = foldItemWords(lettersFor(raw) ?? raw),
        thing = _words.list[item.id];
    final names = [
      canonicalDisplayName(item, lang: lang),
      for (final l in [lang, ...kWordLanguages]) ...?thing?.names(l),
      ..._rowNames(item),
    ];
    if (names.any((name) => name.toLowerCase() == raw.trim().toLowerCase())) {
      return _capital(raw.trim());
    }
    // "Kase" for "Käse".
    for (final name in names) {
      if (foldItemWords(name) == folded) return _capital(name);
    }
    // Words there are, in whatever language, have no slip in them.
    if (!misread && folded.split(' ').every(_words.list.has)) {
      return _capital(raw.trim());
    }
    final words = ' '.allMatches(folded).length,
        most = folded.length < 8 ? 1 : 2;
    for (final some in [thing?.names(lang) ?? const <String>[], names]) {
      for (var slips = 1; slips <= most && folded.length > 2; slips++) {
        for (final name in some) {
          final other = foldItemWords(name);
          if (' '.allMatches(other).length == words &&
              editDistance(other, folded) == slips) {
            return _capital(name);
          }
        }
      }
    }
    return _capital(misread ? names.first : raw.trim());
  }

  static Iterable<String> _rowNames(CanonicalItemsTableData item) => [
        item.nameEn,
        item.nameDe,
        item.nameFr,
        item.nameEs
      ].where((name) => name.isNotEmpty);

  static String _capital(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}
