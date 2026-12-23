import '../../../storage/app_database.dart';
import '../../canonical_display.dart';
import '../../household_prior_service.dart';
import '../canonical_resolver_service.dart'
    show ResolveAlternative, ResolveResult;
import '../grocery_classifier_service.dart';
import '../static_embedding_service.dart';
import 'calibrated_scorer.dart';
import 'candidate_generator.dart';
import 'resolution_candidate.dart';
import 'resolution_features.dart';
import 'string_sim.dart';

/// Plan 037 — the genius resolution path.
///
/// generate (union of all sources) → feature vector per candidate → calibrated
/// P(correct) → argmax. Returns the same [ResolveResult] the old sequential
/// resolver does, but the `score` is now a *calibrated* probability, and the
/// choice considers every contender plus the household prior — so a word that
/// collides as an alias of the wrong item no longer wins on an arbitrary tie.
class EnsembleResolver {
  final AppDatabase _db;
  final CandidateGenerator _generator;
  final CalibratedScorer? _injectedScorer;

  /// The household prior that also ranks typed suggestions and restock. When
  /// set, resolution reads its cached context instead of re-reading purchase
  /// history on every call, and the two can no longer disagree about what the
  /// household buys.
  final HouseholdPriorService? _prior;

  /// Cached load of the fitted weights bundle (one load per resolver), used
  /// only when no scorer is injected.
  Future<CalibratedScorer>? _scorerFuture;

  EnsembleResolver(
    this._db, {
    GroceryClassifierService? classifier,
    StaticEmbeddingService? embedder,
    CalibratedScorer? scorer,
    CandidateGenerator? generator,
    HouseholdPriorService? prior,
  })  : _generator = generator ??
            CandidateGenerator(_db, classifier: classifier, embedder: embedder),
        _injectedScorer = scorer,
        _prior = prior;

  Future<CalibratedScorer> _ensureScorer() {
    final injected = _injectedScorer;
    if (injected != null) return Future.value(injected);
    return _scorerFuture ??= CalibratedScorer.load();
  }

  /// Resolves [rawText] for [groupId]. Pass [context] to supply the household
  /// prior explicitly (eval/tests); when omitted it is built from the DB
  /// (purchase history). [listContext] are canonical ids already on the current
  /// list, used for the co-occurrence signal when building from the DB.
  Future<ResolveResult> resolve(
    String rawText,
    String groupId, {
    ResolutionContext? context,
    List<String> listContext = const [],
  }) async {
    final query = normaliseText(rawText);
    final scorer = await _ensureScorer();
    // What the household said about these very words settles it.
    final lesson = await _db.newestWordLesson(groupId: groupId, word: query);
    if (lesson?.kind == 'alias') {
      final items = await _db
          .getCanonicalItemsByIds([lesson!.resolvedCanonicalItemId ?? '']);
      if (items.firstOrNull case final item?) {
        return ResolveResult(
          canonicalItemId: item.id,
          displayName: _preferredName(item),
          score: 1,
          autoThreshold: scorer.tauAuto,
          reviewThreshold: scorer.tauReview,
          taught: true,
        );
      }
    }
    final refused =
        lesson?.kind == 'reject' ? lesson!.resolvedCanonicalItemId : null;
    final candidates = [
      for (final c in await _generator.generate(rawText, groupId))
        if (c.canonicalItemId != refused) c,
    ];
    if (candidates.isEmpty) {
      return ResolveResult(displayName: _titleCase(rawText), score: 0);
    }

    final ctx = context ?? await buildContext(groupId, listContext);

    final scored = <_Scored>[];
    for (final c in candidates) {
      final features = buildResolutionFeatures(c, query, ctx);
      scored.add(_Scored(c, scorer.score(features), features));
    }
    scored.sort((a, b) => b.p.compareTo(a.p));

    final best = scored.first;
    final alternatives = scored
        .skip(1)
        .take(3)
        .map((s) => ResolveAlternative(
              canonicalItemId: s.c.canonicalItemId,
              displayName: _preferredName(s.c.item),
            ))
        .toList();
    var p = best.p;
    // Not a grocery at all, as far as the household is concerned.
    if (lesson?.kind == 'reject' && refused == null && p >= scorer.tauAuto) {
      p = scorer.tauAuto - 0.01;
    }
    // Under four characters one edit is a third of the word, and the seed's
    // generated abbreviations of that length are arbitrary ("prn" is plum's),
    // so a short query links only on the household's own evidence: the
    // item's own name, this household's alias, or an item it buys ("Ri" in a
    // household that buys rice). Anything else is offered, never linked
    // silently.
    if (query.length < kMinUniqueAliasLength &&
        !best.isExact &&
        !best.isHouseholdItem &&
        p >= scorer.tauAuto) {
      p = scorer.tauAuto - 0.01;
    }

    return ResolveResult(
      canonicalItemId: best.c.canonicalItemId,
      displayName: _preferredName(best.c.item),
      score: p,
      alternatives: alternatives,
      autoThreshold: scorer.tauAuto,
      reviewThreshold: scorer.tauReview,
    );
  }

  /// Builds the household prior from purchase history (frequency + recency) and,
  /// when a [listContext] is given, the co-occurrence affinity to the list.
  Future<ResolutionContext> buildContext(
    String groupId,
    List<String> listContext,
  ) async {
    final prior = _prior;
    if (prior != null) return _contextFromPrior(prior, groupId, listContext);
    final history = await _db.getGroupPurchaseHistory(groupId: groupId);
    final counts = <String, int>{};
    final lastAt = <String, DateTime>{};
    for (final row in history) {
      final id = row.canonicalItemId;
      if (id == null) continue;
      counts[id] = (counts[id] ?? 0) + 1;
      final prev = lastAt[id];
      if (prev == null || row.purchasedAt.isAfter(prev)) {
        lastAt[id] = row.purchasedAt;
      }
    }
    final now = DateTime.now();
    final days = {
      for (final e in lastAt.entries)
        e.key: now.difference(e.value).inDays.clamp(0, 1 << 30),
    };

    final cooc = <String, double>{};
    if (listContext.isNotEmpty) {
      var maxC = 0;
      final raw = <String, int>{};
      for (final id in listContext) {
        final rows = await _db.getTopCooccurrences(
            groupId: groupId, itemId: id, limit: 15);
        for (final r in rows) {
          final other = r.itemAId == id ? r.itemBId : r.itemAId;
          raw[other] = (raw[other] ?? 0) + r.count;
          if (raw[other]! > maxC) maxC = raw[other]!;
        }
      }
      if (maxC > 0) {
        for (final e in raw.entries) {
          cooc[e.key] = e.value / maxC;
        }
      }
    }

    return ResolutionContext(
      purchaseCounts: counts,
      daysSinceLastPurchase: days,
      cooccurrence: cooc,
    );
  }

  Future<ResolutionContext> _contextFromPrior(
    HouseholdPriorService prior,
    String groupId,
    List<String> listContext,
  ) async {
    final base = await prior.baseContext(groupId);
    final days = <String, int>{};
    final cooc = <String, double>{};
    for (final id in base.repertoireIds) {
      final since = base.daysSince(id);
      if (since != null) days[id] = since;
      if (listContext.isNotEmpty) {
        final affinity = prior
            .featuresFor(id, base, listContextIds: listContext)
            .cooccurrence;
        if (affinity > 0) cooc[id] = affinity;
      }
    }
    return ResolutionContext(
      purchaseCounts: base.lifetimeCounts,
      daysSinceLastPurchase: days,
      cooccurrence: cooc,
    );
  }

  static String _preferredName(CanonicalItemsTableData item) =>
      _titleCase(canonicalDisplayName(item));

  static String _titleCase(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

class _Scored {
  final ResolutionCandidate c;
  final double p;
  final List<double> features;
  _Scored(this.c, this.p, this.features);

  /// The query is this item's own name or one of the household's aliases.
  bool get isExact => c.isHouseholdAlias || features[1] == 1.0;

  /// This household has bought the item before (its purchase frequency).
  bool get isHouseholdItem => features[6] > 0;
}
