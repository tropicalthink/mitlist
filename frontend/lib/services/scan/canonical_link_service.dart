import 'package:flutter/foundation.dart';

import 'canonical_resolver_service.dart';

/// Applies the conservative acceptance rule used when linking ordinary typed
/// list text to the local canonical grocery graph.
///
/// Scan review can ask a person about uncertain matches. Background linking
/// cannot, so it only accepts candidates at the resolver's calibrated auto
/// threshold and leaves everything else unlinked.
class CanonicalLinkService {
  CanonicalLinkService(this._resolver);

  final CanonicalResolverService _resolver;

  Future<ResolutionContext> prepareContext(String groupId) =>
      _resolver.prepareContext(groupId);

  Future<String?> resolveHighConfidence(
    String itemName,
    String groupId, {
    ResolutionContext? context,
  }) async {
    final result = await resolveHighConfidenceResult(
      itemName,
      groupId,
      context: context,
    );
    return result?.canonicalItemId;
  }

  Future<ResolveResult?> resolveHighConfidenceResult(
    String itemName,
    String groupId, {
    ResolutionContext? context,
  }) async {
    final result = await _resolver.resolve(
      itemName,
      groupId,
      context: context,
    );
    final id = acceptedCanonicalId(result);
    return id == null ? null : result;
  }

  /// Links the names of one batch (a recipe's ingredients, a week of
  /// meals) with the household's purchase history read once. A name that
  /// cannot be linked confidently, or fails, stays unlinked.
  Future<Future<String?> Function(String name)> batchLinker(
      String groupId) async {
    ResolutionContext? context;
    try {
      context = await prepareContext(groupId);
    } catch (_) {
      // Each name is then resolved without the shared context.
    }
    return (name) async {
      if (name.trim().isEmpty) return null;
      try {
        return await resolveHighConfidence(
          name,
          groupId,
          context: context,
        );
      } catch (_) {
        return null;
      }
    };
  }

  @visibleForTesting
  static String? acceptedCanonicalId(ResolveResult result) {
    final id = result.canonicalItemId;
    if (id == null ||
        result.score <
            (result.autoThreshold ?? CanonicalResolverService.links)) {
      return null;
    }
    return id;
  }
}
