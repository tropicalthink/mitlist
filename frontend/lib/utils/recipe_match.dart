/// Telling whether two recipes are the same one, and the word folding that
/// takes. Apart from recipe_inference.dart, whose dish and cuisine words only
/// the recipe screens need.
library;

/// Whether two links open the same recipe page, whatever their scheme,
/// "www.", trailing slash, fragment or tracking parameters.
bool sameRecipeLink(String a, String b) {
  final key = _linkKey(a);
  return key.isNotEmpty && key == _linkKey(b);
}

/// What to search a library for to find [link] however a saved copy wrote
/// it: its host and path, without scheme, "www." or parameters. Empty for
/// something that is not a link.
String recipeLinkSearch(String link) {
  final uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return '';
  return _hostAndPath(uri);
}

String _hostAndPath(Uri uri) =>
    uri.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '') +
    uri.path.replaceFirst(RegExp(r'/+$'), '');

String _linkKey(String link) {
  final uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return '';
  final query = [
    for (final MapEntry(:key, :value) in uri.queryParameters.entries)
      if (!key.startsWith('utm_') && key != 'fbclid' && key != 'gclid')
        '$key=$value',
  ]..sort();
  final page = _hostAndPath(uri);
  return query.isEmpty ? page : '$page?${query.join('&')}';
}

/// Whether two ingredient lists are mostly the same: at least three in five
/// lines of the shorter one share a word with a line of the other. An empty
/// list cannot tell two recipes apart, so it counts as the same.
bool mostlySameIngredients(Iterable<String> a, Iterable<String> b) {
  List<Set<String>> words(Iterable<String> lines) => [
        for (final line in lines)
          {
            for (final word in foldRecipeText(line).split(' '))
              if (word.length >= 3 && !RegExp(r'^\d').hasMatch(word)) word,
          },
      ]..removeWhere((line) => line.isEmpty);
  final left = words(a);
  final right = words(b);
  if (left.isEmpty || right.isEmpty) return true;
  final (shorter, longer) =
      left.length <= right.length ? (left, right) : (right, left);
  final shared = shorter
      .where((line) => longer.any((other) => other.any(line.contains)))
      .length;
  return shared * 5 >= shorter.length * 3;
}

/// Lowercase with accents folded ("Crème brûlée" is "creme brulee"), every
/// run of anything but letters and digits one space.
String foldRecipeText(String text) => recipeWord
    .allMatches(text)
    .map((match) => foldRecipeWord(match[0]!))
    .join(' ');

/// One word, lowercase, accents folded.
String foldRecipeWord(String word) =>
    word.toLowerCase().split('').map((char) => _accents[char] ?? char).join();

final recipeWord = RegExp(r'[\p{L}\p{N}]+', unicode: true);

const _accents = {
  'à': 'a',
  'á': 'a',
  'â': 'a',
  'ã': 'a',
  'ä': 'a',
  'å': 'a',
  'ç': 'c',
  'è': 'e',
  'é': 'e',
  'ê': 'e',
  'ë': 'e',
  'ì': 'i',
  'í': 'i',
  'î': 'i',
  'ï': 'i',
  'ñ': 'n',
  'ò': 'o',
  'ó': 'o',
  'ô': 'o',
  'õ': 'o',
  'ö': 'o',
  'ù': 'u',
  'ú': 'u',
  'û': 'u',
  'ü': 'u',
  'ý': 'y',
  'ÿ': 'y',
  'ß': 'ss',
  'œ': 'oe',
  'æ': 'ae',
  'ø': 'o',
};
