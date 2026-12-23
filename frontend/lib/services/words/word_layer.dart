/// Which word layer the app runs on, in one place while both are here: the
/// small model and name list (lib/services/words), or the catalogue, embedder
/// and classifier before them (--dart-define=TINY_WORDS=false).
const kTinyWords = bool.fromEnvironment('TINY_WORDS', defaultValue: true);
