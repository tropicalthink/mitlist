import 'package:flutter/foundation.dart';

import 'scan/canonical_link_service.dart';

typedef GroceryLinkResolver = Future<String?> Function(
  String text,
  String groupId,
);

/// The category an expense's description names, worked out on the device:
/// first the words and store names in [categoryFromWords], then, for
/// groceries only, the household-aware grocery resolver ("milk & bread").
/// Null when unsure: the person picks, and a wrong guess is worse than none.
class GroceryExpenseCategoryService {
  GroceryExpenseCategoryService(CanonicalLinkService links)
      : _resolve =
            ((text, groupId) => links.resolveHighConfidence(text, groupId));

  @visibleForTesting
  GroceryExpenseCategoryService.withResolver(this._resolve);

  final GroceryLinkResolver _resolve;

  static final RegExp _merchantPattern = RegExp(
    r'\b(grocer(?:y|ies)|supermarket|rewe|aldi|lidl|edeka|kaufland|tesco|carrefour|costco|whole foods|trader joe.?s)\b',
    caseSensitive: false,
  );

  /// Chains whose names are also ordinary words ("penny stocks", "netto" is
  /// German for "net"): only the bare store name counts.
  static final RegExp _ambiguousMerchantPattern = RegExp(
    r'^(penny|netto)(\s+markt)?$',
    caseSensitive: false,
  );

  /// Words that mark spending as something other than a grocery shop, even
  /// when the rest names food: a water bill, a coffee at a café, beers at a
  /// bar. The resolver only knows what items are, not where they were bought.
  static final RegExp _notGroceriesPattern = RegExp(
    r'\b(bill|rent|utilit(?:y|ies)|electricity|internet|phone|insurance|'
    r'subscription|restaurant|cafe|bar|pub|dinner|lunch|breakfast|brunch|'
    // Not "delivery": a milk round or grocery delivery is groceries.
    r'takeaway|takeout|tip|ticket|cinema|movie|fuel|petrol|gas|'
    r'taxi|uber|flight|hotel|gift|present|party|'
    r'strom|handy|abo|kneipe|essen gehen|kino|benzin|flug|feier)\b'
    // German compounds put the telling word last ("Wasserrechnung",
    // "Kfz-Versicherung", "Pizzalieferung"), so these match as word endings.
    r'|(rechnung|miete|nebenkosten|versicherung|trinkgeld|'
    r'abendessen|mittagessen|frühstück|tanken|geschenk)\b'
    // Dart's \b only knows ASCII letters, so it never fires after "é".
    r'|\bcafé(?![a-z])',
    caseSensitive: false,
  );

  Future<String?> suggest(String description, String groupId) async {
    final trimmed = description.trim();
    if (trimmed.length < 2) return null;
    final named = categoryFromWords(trimmed);
    if (named != null) return named;
    if (_notGroceriesPattern.hasMatch(trimmed)) return null;
    if (_merchantPattern.hasMatch(trimmed) ||
        _ambiguousMerchantPattern.hasMatch(trimmed)) {
      return 'groceries';
    }

    // Try the full description first, then a small bounded set of receipt-like
    // fragments ("milk & bread", "apples, yogurt"). Never model-scan an
    // unbounded note.
    final candidates = <String>{trimmed};
    candidates.addAll(
      trimmed
          .split(RegExp(r'[,;&+/]'))
          .map((part) => part.trim())
          .where((part) => part.length >= 2)
          .take(6),
    );
    for (final candidate in candidates.take(7)) {
      if (await _resolve(candidate, groupId) != null) return 'groceries';
    }
    return null;
  }
}

/// Words that name an expense's category in the app's five languages, one
/// table per category. A plain entry matches a whole word; "*x" matches a
/// word ending in x and "x*" one starting with it (German and Dutch build
/// compounds: "Internetrechnung", "schoonmaakspullen"); an entry with a
/// space matches those words in a row. Phrases are tried first, then single
/// words in [_categoryOrder]; [_weakWords] only count when nothing else did.
const Map<String, List<String>> _categoryWords = {
  'health': [
    'pharmacy',
    'chemist',
    'doctor',
    'dentist',
    'gp',
    'painkillers',
    'medicine',
    'prescription',
    'physio',
    'gym',
    'apotheke',
    'arzt',
    '*arzt',
    'medikamente',
    'fitnessstudio',
    'apotheek',
    'huisarts',
    'tandarts',
    'pharmacie',
    'médecin',
    'dentiste',
    'farmacia',
    'médico',
    'dentista',
    'gimnasio',
  ],
  'utilities': [
    'rent',
    'electricity',
    'electric',
    'gas',
    'internet',
    'internet*',
    'broadband',
    'wifi',
    'phone',
    'mobile',
    'water bill',
    'council tax',
    'tv licence',
    'tv license',
    'utilities',
    'utility',
    'heating',
    'miete',
    'strom',
    'strom*',
    'nebenkosten',
    'heizung',
    'wasser*',
    'gasrechnung',
    'rundfunk*',
    'handy*',
    'vodafone',
    'telekom',
    'o2',
    'huur',
    'energie*',
    'gasrekening',
    'ziggo',
    'kpn',
    'water*',
    'gemeentelijke*',
    'loyer',
    'électricité',
    'edf',
    'engie',
    'eau',
    'chauffage',
    'alquiler',
    'luz',
    'agua',
    'calefacción',
    'comunidad',
  ],
  'transport': [
    'train',
    'trains',
    'bus',
    'tram',
    'metro',
    'tube',
    'taxi',
    'uber',
    'lyft',
    'bolt',
    'fuel',
    'petrol',
    'diesel',
    'parking',
    'oyster',
    'car',
    'rental',
    'flight',
    'flights',
    'toll',
    'bahn',
    'bahn*',
    'tanken',
    'deutschlandticket',
    'parkhaus',
    'parken',
    'parkplatz',
    'benzin',
    'ns',
    'ov',
    'ov-chipkaart',
    'benzine',
    'parkeren',
    'treinkaartjes',
    'trein*',
    'essence',
    'sncf',
    'péage',
    'billets de train',
    'gasolina',
    'renfe',
    'billete de tren',
    'aparcamiento',
  ],
  'entertainment': [
    'netflix',
    'spotify',
    'disney',
    'disney+',
    'hbo',
    'prime video',
    'cinema',
    'movie',
    'movies',
    'concert',
    'gig',
    'board game',
    'bowling',
    'theatre',
    'theater',
    'museum',
    'kino',
    'konzert*',
    'bioscoop',
    'cinéma',
    'cine',
    'concierto',
    'entradas concierto',
  ],
  'dining': [
    'restaurant',
    'restaurant*',
    'dinner',
    'lunch',
    'brunch',
    'breakfast',
    'takeaway',
    'takeout',
    'pizza',
    'sushi',
    'burger',
    'kebab',
    'pub',
    'bar',
    'drinks',
    'café',
    'cafe',
    'deliveroo',
    'uber eats',
    'just eat',
    "mcdonald's",
    'mcdonalds',
    'pizza night',
    'abendessen',
    'mittagessen',
    'frühstück',
    'döner',
    'lieferando',
    'essen gehen',
    'thuisbezorgd',
    'uit eten',
    'resto',
    'dîner',
    'déjeuner',
    'restaurante',
    'cena',
    'tapas',
    'cañas',
  ],
  'household': [
    'toilet paper',
    'cleaning',
    'cleaning supplies',
    'ikea',
    'vacuum',
    'light bulbs',
    'bulbs',
    'bin bags',
    'washing powder',
    'detergent',
    'hardware store',
    'putz*',
    'klopapier',
    'toilettenpapier',
    'baumarkt',
    'spül*',
    'drogerie',
    'dm',
    'waschmittel',
    'schoonmaak*',
    'hema',
    'wc-papier',
    'ménager*',
    'papier toilette',
    'limpieza',
    'papel higiénico',
    'detergente',
  ],
  'groceries': [
    'groceries',
    'grocery',
    'supermarket',
    'weekly shop',
    'rewe',
    'aldi',
    'lidl',
    'edeka',
    'kaufland',
    'tesco',
    "sainsbury's",
    'sainsburys',
    'asda',
    'carrefour',
    'costco',
    'whole foods',
    "trader joe's",
    'einkauf',
    '*einkauf',
    'einkaufs*',
    'einkäufe',
    '*einkäufe',
    'lebensmittel',
    'albert heijn',
    'ah',
    'jumbo',
    'dirk',
    'boodschappen',
    'courses',
    'monoprix',
    'leclerc',
    'mercadona',
    'supermercado',
    'compra',
    'compras',
  ],
};

const List<String> _categoryOrder = [
  'health',
  'utilities',
  'transport',
  'entertainment',
  'dining',
  'household',
  'groceries',
];

/// Words that say "a bill" without saying for what.
const List<String> _weakWords = [
  'bill',
  '*rechnung',
  'rechnung',
  '*rekening',
  'rekening',
  'facture',
  'factura',
];

final RegExp _wordBreak = RegExp(r"[^\p{L}\p{N}'+-]+", unicode: true);

/// The category the words of [description] name, or null.
String? categoryFromWords(String description) {
  final words = description
      .toLowerCase()
      .replaceAll('’', "'")
      .split(_wordBreak)
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return null;
  final spaced = ' ${words.join(' ')} ';

  bool matches(String entry) {
    if (entry.contains(' ')) return spaced.contains(' $entry ');
    if (entry.startsWith('*')) {
      final end = entry.substring(1);
      return words.any((w) => w.length > end.length && w.endsWith(end));
    }
    if (entry.endsWith('*')) {
      final start = entry.substring(0, entry.length - 1);
      return words.any((w) => w.length > start.length && w.startsWith(start));
    }
    return words.contains(entry);
  }

  for (final category in _categoryOrder) {
    if (_categoryWords[category]!.any((e) => e.contains(' ') && matches(e))) {
      return category;
    }
  }
  for (final category in _categoryOrder) {
    if (_categoryWords[category]!.any((e) => !e.contains(' ') && matches(e))) {
      return category;
    }
  }
  if (_weakWords.any(matches)) return 'utilities';
  return null;
}
