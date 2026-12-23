import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'canonical_resolver_service.dart';
import 'everyday_groceries.dart';
import 'resolution/resolution_features.dart';

/// Applies the conservative acceptance rule used when linking ordinary typed
/// list text to the local canonical grocery graph.
///
/// Scan review can ask a person about uncertain matches. Background linking
/// cannot, so it only accepts candidates at the resolver's calibrated auto
/// threshold and leaves everything else unlinked.
class CanonicalLinkService {
  CanonicalLinkService(this._resolver);

  final CanonicalResolverService _resolver;

  Future<ResolutionContext?> prepareContext(
    String groupId, {
    List<String> listContext = const [],
  }) {
    return _resolver.prepareContext(groupId, listContext: listContext);
  }

  Future<String?> resolveHighConfidence(
    String itemName,
    String groupId, {
    List<String> listContext = const [],
    ResolutionContext? context,
  }) async {
    final result = await resolveHighConfidenceResult(
      itemName,
      groupId,
      listContext: listContext,
      context: context,
    );
    return result?.canonicalItemId;
  }

  Future<ResolveResult?> resolveHighConfidenceResult(
    String itemName,
    String groupId, {
    List<String> listContext = const [],
    ResolutionContext? context,
  }) async {
    final result = await _resolver.resolve(
      itemName,
      groupId,
      listContext: listContext,
      context: context,
    );
    final id = acceptedCanonicalId(result);
    if (id == null) return null;
    // The catalog reads "Rosinen" as raisin bread; what the household made
    // its own (a UUID) or said itself is theirs to keep.
    if (!result.taught &&
        isOutsideCatalog(itemName) &&
        !Uuid.isValidUUID(fromString: id)) {
      return null;
    }
    return result;
  }

  /// Links the names of one batch (a recipe's ingredients, a week of
  /// meals) with one household context built up front: purchase history and
  /// [listContext], the canonical ids already on the list. A name that
  /// cannot be linked confidently, or fails, stays unlinked.
  Future<Future<String?> Function(String name)> batchLinker(
    String groupId, {
    List<String> listContext = const [],
  }) async {
    ResolutionContext? context;
    try {
      context = await prepareContext(groupId, listContext: listContext);
    } catch (_) {
      // Each name is then resolved without the shared context.
    }
    return (name) async {
      if (name.trim().isEmpty) return null;
      try {
        return await resolveHighConfidence(
          name,
          groupId,
          listContext: listContext,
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
    if (id == null || result.score < (result.autoThreshold ?? 0.85)) {
      return null;
    }
    return id;
  }
}
