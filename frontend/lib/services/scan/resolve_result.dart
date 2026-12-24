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
  /// Null when it is only another way to read what is written.
  final String? canonicalItemId;
  final String displayName;

  const ResolveAlternative({
    this.canonicalItemId,
    required this.displayName,
  });
}
