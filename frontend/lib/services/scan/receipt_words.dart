/// The words tills print, in the languages the app speaks and the ones next
/// door. Compared folded: lower case, without accents.
library;

/// What a row of a receipt is, going by its words.
enum ReceiptRowKind {
  total,
  subtotal,

  /// Tax worked out of the prices (Europe) or added to them (US).
  tax,

  /// How it was paid, and the change.
  payment,

  /// A figure that changes nothing: savings so far, points, a price per kilo.
  note,
  other,
}

const _accents = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ç': 'c', //
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ì': 'i', 'í': 'i', 'î': 'i',
  'ï': 'i', 'ñ': 'n', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
  'ø': 'o', 'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ý': 'y', 'ÿ': 'y',
  'ß': 'ss', 'œ': 'oe', 'æ': 'ae',
};

/// Lower case without accents.
String foldReceiptText(String text) {
  final out = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    out.write(_accents[char] ?? char);
  }
  return out.toString();
}

/// Only the letters, folded: "S u m m e" and "6 SUBTOTAL" become "summe" and
/// "subtotal".
String receiptLetters(String text) =>
    foldReceiptText(text).replaceAll(RegExp(r'[^\p{L}]', unicode: true), '');

RegExp _words(String pattern) => RegExp(r'(?<![a-z])(?:' + pattern + r')');

final _subtotal = RegExp(
    r'^(?:\d+)?(?:subtot|soustot|sstotal|stotal|zwischens|zwsumme|totaalvoor|'
    r'totalavant|totalantes|totalpartiel|nettotal|warenwert|einkaufswert)');

final _totalLetters =
    RegExp(r'^(?:grand|artikel|art|articulos|articles?|items?|nart|n)*'
        r'(?:total|totaal|summe|sumne|gesamt|endsumme|endbetrag|betrag|'
        r'montant(?:du|ttc|total|$)|importe(?:total|$)|apayer|apagar|'
        r'balance(?:due|topay|$)|amountdue|totale)|'
        r'^(?:nog|bedrag)?tebetalen|zuzahlen|zubezahlen|resteapayer|netapayer|'
        r'totalapagar|totalapayer|amountpaid|aldipreis|totaldue|balancetopay|'
        r'balancedue|balancebeforededuc|^tobepaid|^topay$|^importe$|^tot$');

/// "Total" of something else than the shop.
final _notTheTotal = _words(r'descompt|descuento|dto\b|ahorr|remise|avantage|'
    r'economi|saving|saved|discount|korting|voordeel|rabatt|erspar|gespart|'
    r'ohne |sans |without|excl|point|punt|acumulat|acumulad|cagnott|fidelit|eligib|coupon|ht\b|'
    r'hors tax|netto\b|unidades|bultos|qty|lignes?\b|number of|eligible');

final _taxWord = _words(r'mwst|ust\b|tva\b|t\.v\.a|iva\b|i\.v\.a|btw\b|vat\b|'
    r'steuer|taxe\b|impuesto|cuota|base imp|bas\.? imp|h\.t|ttc\b.*\bht\b|'
    r'brutto\b|netto\b.*(?:mwst|steuer|brutto)');

final _included = _words(r'inclu|inkl|incl|ttc|inbegr');

/// Taxes and fees a US till adds under the items.
final _addedTax = _words(r'(?:sales |state |city |county |food |local |ny |nj |'
    r'pa |ca )*tax(?:able)?\b|tax \d');

/// Words of payment that also end the names of things: "GREETINGS CARD",
/// "PEANUT BAR". They count only at the start of a row.
final _paymentFirst = RegExp(r'^\W*(?:card|ec|bar|cb|c\.b|carte|change|credit|'
    r'debit|mc|snap|cash|auth)\b');

final _payment = _words(r'visa|mastercard|master card|maestro|v ?pay\b|amex|'
    r'american express|cards? tend|karte|kartenz|credit card|debit card|girocard|'
    r'ec.?cash|ec.?karte|bargeld|gegeben|ruckgeld|zuruck|'
    r'carte banc|cartes|especes|cheque|ticket rest|t restau|'
    r'titre rest|swile|edenred|conecs|rendu|a rendre|paiement|paye\b|regle|'
    r'tarjeta|targeta|targetes|efectiu|efectivo|entrega|canvi\b|cambio\b|'
    r'devoluc|bizum|contant|pinnen|\(?pin\)?\b|pinbetal|bankpas|betaalpas|'
    r'betaling|betaald|bancontact|payconiq|wisselgeld|terug\b|afronding|paypal|'
    r'apple pay|google pay|contactless|tender|payment|paid\b|zahlung|bezahlt|'
    r'geg\.|gutschein|gift ?card|ebt\b|authori|terminal|pago\b');

final _note = _words(r'you saved|you save|your saving|total saving|savings at|'
    r'saved\b|you would|sie sparen|gespart|erspar|ersparnis|sparvorteil|'
    r'vous avez econom|dont\b|economi|avantage|cagnott|jouw voordeel|'
    r'uw voordeel|totale? voordeel|u bespaar|bespaard|ha ahorrado|ahorro|'
    r'has ahorrad|heu estalvi|descuentos? total|points?\b|punkte|puntos|'
    r'zegels|koopzegels|payback|reg(?:ular)? price|reg\b|was\b|orig(?:inal)? |'
    r'number of|items sold|nombre d|anzahl|aantal art|unidades|prix kg|'
    r'prix.?kilo|preis.?kg|solde|saldo|balance on|you could|clubcard points');

/// Money off.
final _discount = _words(r'rabatt|nachlass|abzug|preisvorteil|aktion\b|coupon|'
    r'discount|saving|multibuy|multisave|offer\b|promo|clubcard|nectar|'
    r'member|\d+ for \d|meal deal|remise|reduc|bon d.?achat|bon red|lot\b|'
    r'offre|immediate|imm\.|korting|actie|bonus|voordeel|gratis|descuento|dto|'
    r'dcto|descompte|oferta|ahorro|vale\b|sconto|savers|store card|'
    r'\d ?x ?\d gratis|-? ?\d{1,2} ?%');

/// A deposit, paid or handed back.
final _deposit = _words(r'pfand|leergut|einweg|mehrweg|statiegeld|leeggoed|'
    r'emballage|consigne|deposit|crv\b|ca redemp|bottle dep|envase|fianza|'
    r'retour ?(?:fles|emb)|dep\b');

final _reduced = RegExp(
    r'^(?:reducedprice|pricereduced|preisreduziert|reduziert|prezzoridotto|'
    r'prixreduit|priceoverride|manualprice)$');

final _strayLetter = RegExp(r'^[^a-z]*[a-z](?=[^a-z]+[a-z]{3})');

ReceiptRowKind receiptRowKind(String label) {
  final folded = foldReceiptText(label);
  var letters = receiptLetters(label);
  if (letters.isEmpty) return ReceiptRowKind.other;
  // A tax letter or a smudge in front: "* B BALANCE".
  final rest = receiptLetters(folded.replaceFirst(_strayLetter, ''));
  if (_totalLetters.hasMatch(rest)) letters = rest;
  if (_subtotal.hasMatch(letters)) return ReceiptRowKind.subtotal;
  if (_totalLetters.hasMatch(letters)) {
    if (_taxWord.hasMatch(folded) && !_included.hasMatch(folded)) {
      return ReceiptRowKind.tax;
    }
    return _notTheTotal.hasMatch(folded)
        ? ReceiptRowKind.note
        : ReceiptRowKind.total;
  }
  if (_taxWord.hasMatch(folded) || _addedTax.hasMatch(folded)) {
    return ReceiptRowKind.tax;
  }
  if (_note.hasMatch(folded)) return ReceiptRowKind.note;
  if (_payment.hasMatch(folded) || _paymentFirst.hasMatch(folded)) {
    return ReceiptRowKind.payment;
  }
  return ReceiptRowKind.other;
}

/// Sales tax a US till adds, not a table of the tax already inside.
bool isAddedTax(String label) => _addedTax.hasMatch(foldReceiptText(label));

bool isDiscountLabel(String label) =>
    _discount.hasMatch(foldReceiptText(label));

bool isDepositLabel(String label) => _deposit.hasMatch(foldReceiptText(label));

/// "REDUCED PRICE": the new price of the line above.
bool isPriceModifier(String label) => _reduced.hasMatch(receiptLetters(label));

/// "Actie Eat Natural", "Van 1.85 voor", "reprijs": the better price of the
/// line above, printed under a name that has none in the price column.
bool isBetterPrice(String label) =>
    _betterPrice.hasMatch(foldReceiptText(label));

final _betterPrice = RegExp(r'^\W*(?:actie\b|van\b|repri|afgeprijsd|nu voor)');

/// Words a shop's own name is made with, as letters only.
const receiptShopWords = <String>{
  // de, nl
  'markt', 'supermarkt', 'frischemarkt', 'getrankemarkt', 'biomarkt',
  'hofladen', 'dorfladen', 'bioladen', 'backerei', 'metzgerei', 'konditorei',
  'bakkerij', 'slagerij', 'slijterij', 'buurtsuper', 'winkel',
  // en
  'market', 'supermarket', 'foods', 'grocery', 'groceries', 'grocers',
  'store', 'stores', 'bakery', 'butchers', 'superstore', 'minimarket',
  // fr
  'marche', 'supermarche', 'epicerie', 'boulangerie', 'boucherie',
  'fromagerie', 'primeur', 'superette',
  // es
  'supermercado', 'supermercados', 'mercado', 'autoservicio', 'panaderia',
  'carniceria', 'fruteria', 'alimentacion',
};

/// Shops by the letters of the name on the receipt. Longer names win over
/// shorter ones inside them ("Carrefour City" is Carrefour, "INTERSPAR" is
/// not SPAR).
const receiptChains = <String, String>{
  // de, at, ch
  'aldi': 'ALDI',
  'lidl': 'Lidl',
  'lidlplus': 'Lidl',
  'rewe': 'REWE',
  'edeka': 'EDEKA',
  'ecenter': 'EDEKA',
  'penny': 'PENNY',
  'netto': 'Netto',
  'kaufland': 'Kaufland',
  'norma': 'NORMA',
  'globus': 'Globus',
  'tegut': 'tegut',
  'rossmann': 'Rossmann',
  'dmdrogerie': 'dm',
  'dmdrogeriemarkt': 'dm',
  'muller': 'Müller',
  'nahkauf': 'nahkauf',
  'denns': "denn's",
  'dennsbiomarkt': "denn's",
  'alnatura': 'Alnatura',
  'biocompany': 'Bio Company',
  'famila': 'famila',
  'combi': 'Combi',
  'getrankehoffmann': 'Getränke Hoffmann',
  'trinkgut': 'trinkgut',
  'diskaprimemarkt': 'diska',
  'actiondeutschland': 'Action',
  'billa': 'BILLA',
  'hofer': 'HOFER',
  'interspar': 'INTERSPAR',
  'eurospar': 'EUROSPAR',
  'spar': 'SPAR',
  'mpreis': 'MPREIS',
  'migros': 'Migros',
  'coop': 'Coop',
  'denner': 'Denner',
  // uk, ie
  'tesco': 'Tesco',
  'sainsburys': "Sainsbury's",
  'asda': 'Asda',
  'morrisons': 'Morrisons',
  'waitrose': 'Waitrose',
  'iceland': 'Iceland',
  'marksandspencer': 'M&S',
  'marksspencer': 'M&S',
  'mandsfoodhall': 'M&S',
  'ocado': 'Ocado',
  'boots': 'Boots',
  'superdrug': 'Superdrug',
  'poundland': 'Poundland',
  'bmbargains': 'B&M',
  'homebargains': 'Home Bargains',
  'hollandbarrett': 'Holland & Barrett',
  'supervalu': 'SuperValu',
  'dunnesstores': 'Dunnes Stores',
  // us, ca, au
  'woolworths': 'Woolworths',
  'coles': 'Coles',
  'safeway': 'Safeway',
  'kroger': 'Kroger',
  'walmart': 'Walmart',
  'target': 'Target',
  'costco': 'Costco',
  'wholefoods': 'Whole Foods',
  'wholefoodsmarket': 'Whole Foods',
  'traderjoes': "Trader Joe's",
  'savemart': 'Save Mart',
  'publix': 'Publix',
  'shoprite': 'ShopRite',
  'stopshop': 'Stop & Shop',
  'giant': 'Giant',
  'weis': 'Weis',
  'weismarkets': 'Weis',
  'wegmans': 'Wegmans',
  'marketbasket': 'Market Basket',
  'heb': 'H-E-B',
  'meijer': 'Meijer',
  'albertsons': 'Albertsons',
  'vons': 'Vons',
  'ralphs': 'Ralphs',
  'sprouts': 'Sprouts',
  'winco': 'WinCo',
  'foodlion': 'Food Lion',
  'cvspharmacy': 'CVS',
  'walgreens': 'Walgreens',
  'dollargeneral': 'Dollar General',
  'dollartree': 'Dollar Tree',
  // nl, be
  'albertheijn': 'Albert Heijn',
  'bonuskaart': 'Albert Heijn',
  'jumbo': 'Jumbo',
  'dekamarkt': 'DekaMarkt',
  'hoogvliet': 'Hoogvliet',
  'dirkvandenbroek': 'Dirk',
  'dirk': 'Dirk',
  'plussupermarkt': 'PLUS',
  'vomar': 'Vomar',
  'nettorama': 'Nettorama',
  'ekoplaza': 'Ekoplaza',
  'etos': 'Etos',
  'kruidvat': 'Kruidvat',
  'hema': 'HEMA',
  'makro': 'Makro',
  'sligro': 'Sligro',
  'delhaize': 'Delhaize',
  'colruyt': 'Colruyt',
  'okaycompact': 'OKay',
  // fr
  'carrefour': 'Carrefour',
  'auchan': 'Auchan',
  'fresh': 'Fresh',
  'leclerc': 'E.Leclerc',
  'intermarche': 'Intermarché',
  'monoprix': 'Monoprix',
  'franprix': 'Franprix',
  'casino': 'Casino',
  'superu': 'Super U',
  'hyperu': 'Hyper U',
  'magasinsu': 'Magasins U',
  'biocoop': 'Biocoop',
  'naturalia': 'Naturalia',
  'grandfrais': 'Grand Frais',
  'picard': 'Picard',
  'cora': 'Cora',
  'gifi': 'GiFi',
  // es
  'mercadona': 'Mercadona',
  'alcampo': 'Alcampo',
  'hipercor': 'Hipercor',
  'elcorteingles': 'El Corte Inglés',
  'eroski': 'Eroski',
  'consum': 'Consum',
  'bonpreu': 'Bonpreu',
  'esclat': 'Esclat',
  'caprabo': 'Caprabo',
  'condis': 'Condis',
  'coviran': 'Covirán',
  'lupa': 'Lupa',
  'gadis': 'Gadis',
  'froiz': 'Froiz',
  'ahorramas': 'Ahorramas',
  'bonarea': 'bonÀrea',
  'supermercadosdia': 'Dia',
  'supersol': 'Supersol',
  'veritas': 'Veritas',
  // it
  'esselunga': 'Esselunga',
  'conad': 'Conad',
};

const _months = {
  'jan': 1, 'ene': 1, 'gen': 1, //
  'feb': 2, 'fev': 2, 'febr': 2,
  'mar': 3, 'mrt': 3, 'maa': 3, 'mars': 3, 'marz': 3, 'maer': 3,
  'apr': 4, 'avr': 4, 'abr': 4,
  'may': 5, 'mai': 5, 'mei': 5, 'maig': 5,
  'jun': 6, 'juin': 6,
  'jul': 7, 'juil': 7,
  'aug': 8, 'aou': 8, 'ago': 8,
  'sep': 9, 'set': 9,
  'oct': 10, 'okt': 10,
  'nov': 11,
  'dec': 12, 'dez': 12, 'dic': 12, 'des': 12,
};

/// The month a word names, in any of the languages, or null.
int? receiptMonth(String word) {
  final letters = receiptLetters(word);
  if (letters.length < 3) return null;
  if (letters.startsWith('jui')) return letters.startsWith('juil') ? 7 : 6;
  return _months[letters.length > 3 ? letters.substring(0, 4) : letters] ??
      _months[letters.substring(0, 3)];
}
