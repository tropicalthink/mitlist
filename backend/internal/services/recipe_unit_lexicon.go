package services

// The ingredient unit lexicon: every unit a recipe line can carry, with its
// canonical code, what it measures, its size in grams or millilitres where it
// has a fixed one, and the ways en, de, fr, es and nl pages write it. It is
// data only, so the app can share it later.
//
// Forms are matched case-blind, without accents, with dots optional
// ("c. à s." = "c à s" = "c.à.s") and a glued plural marker ignored
// ("verre(s)" = "verre").

// UnitKind says what a unit measures.
type UnitKind string

const (
	UnitMass   UnitKind = "mass"
	UnitVolume UnitKind = "volume"
	UnitCount  UnitKind = "count"
	UnitLength UnitKind = "length"
)

// IngredientUnit is one unit of the lexicon.
type IngredientUnit struct {
	// Code is the unit in one vocabulary for every language ("tbsp").
	Code string
	Kind UnitKind
	// Factor is the unit in grams (mass), millilitres (volume) or pieces
	// (count); 0 when it has no fixed size.
	Factor float64
	// Container holds a measured amount: "400g can" is one can.
	Container bool
	// Loose stands without a number: "Pinch of salt", "Snufje zout".
	Loose bool
	// Trails may follow the ingredient: "6 garlic cloves", "rosemary sprigs".
	Trails bool
	Forms  []string
	// Suffixes end a compound noun that holds the unit: "Knoblauchzehe".
	Suffixes []string
}

// IngredientUnits is the lexicon.
var IngredientUnits = []IngredientUnit{
	{Code: "g", Kind: UnitMass, Factor: 1, Forms: []string{"g", "gr", "grs", "gm", "gms", "gram", "grams", "gramm", "gramme", "grammes", "gramo", "gramos"}},
	{Code: "kg", Kind: UnitMass, Factor: 1000, Forms: []string{"kg", "kgs", "kgr", "k", "kilo", "kilos", "kilogram", "kilograms", "kilogramm", "kilogramme", "kilogrammes", "kilogramo", "kilogramos"}},
	{Code: "mg", Kind: UnitMass, Factor: 0.001, Forms: []string{"mg", "milligram", "milligrams", "milligramm", "milligramme", "milligrammes", "miligramo", "miligramos"}},
	{Code: "oz", Kind: UnitMass, Factor: 28.3495, Forms: []string{"oz", "ozs", "ounce", "ounces", "onza", "onzas"}},
	{Code: "lb", Kind: UnitMass, Factor: 453.592, Forms: []string{"lb", "lbs", "pound", "pounds", "libra", "libras"}},
	{Code: "ml", Kind: UnitVolume, Factor: 1, Forms: []string{"ml", "mls", "milliliter", "milliliters", "millilitre", "millilitres", "mililitro", "mililitros"}},
	{Code: "cl", Kind: UnitVolume, Factor: 10, Forms: []string{"cl", "centiliter", "centiliters", "centilitre", "centilitres", "centilitro", "centilitros"}},
	{Code: "dl", Kind: UnitVolume, Factor: 100, Forms: []string{"dl", "deciliter", "deciliters", "décilitre", "décilitres", "decilitro", "decilitros"}},
	{Code: "l", Kind: UnitVolume, Factor: 1000, Forms: []string{"l", "lt", "lts", "ltr", "liter", "liters", "litre", "litres", "litro", "litros"}},
	{Code: "tsp", Kind: UnitVolume, Factor: 5, Forms: []string{
		"tsp", "tsps", "teaspoon", "teaspoons", "tl", "teel", "teelöffel", "kl", "kaffeelöffel", "theelepel", "theelepels", "thl", "theel", "koffielepel", "koffielepels",
		"c. à c.", "càc", "cc", "c. à café", "cuil. à café", "cuill. à café", "cuillère à café", "cuillères à café", "c. à thé", "cuillère à thé", "cuillères à thé",
		"cucharadita", "cucharaditas", "cdta", "cdtas", "cdita", "cditas", "cucharada pequeña", "cucharadas pequeñas", "cuchara pequeña"}},
	{Code: "tbsp", Kind: UnitVolume, Factor: 15, Forms: []string{
		"tbsp", "tbsps", "tbs", "tbl", "tbls", "tblsp", "tablespoon", "tablespoons", "el", "essl", "esslöffel", "eßlöffel", "suppenlöffel", "eetlepel", "eetlepels", "el.", "eetl", "soeplepel", "soeplepels",
		"c. à s.", "càs", "cs", "c. à soupe", "cuil. à soupe", "cuill. à soupe", "cuillère à soupe", "cuillères à soupe", "cuillère", "cuillères",
		"cucharada", "cucharadas", "cda", "cdas", "cucharada sopera", "cucharadas soperas", "cuchara", "cucharas"}},
	{Code: "dessertspoon", Kind: UnitVolume, Factor: 10, Forms: []string{"dessertspoon", "dessertspoons", "dsp", "cucharada de postre", "cucharadas de postre", "cucharada postre", "cucharadas postre", "cuillère à dessert", "cuillères à dessert", "c. à dessert"}},
	{Code: "cup", Kind: UnitVolume, Factor: 240, Forms: []string{"cup", "cups", "c", "tasse", "tassen", "kopje", "kopjes", "kop", "taza", "tazas"}},
	{Code: "fl oz", Kind: UnitVolume, Factor: 29.5735, Forms: []string{"fl oz", "fl. oz.", "floz", "fluid ounce", "fluid ounces"}},
	{Code: "pint", Kind: UnitVolume, Factor: 473.176, Forms: []string{"pint", "pints", "pt"}},
	{Code: "quart", Kind: UnitVolume, Factor: 946.353, Forms: []string{"quart", "quarts", "qt"}},
	{Code: "gallon", Kind: UnitVolume, Factor: 3785.41, Forms: []string{"gallon", "gallons", "gal"}},
	{Code: "pinch", Kind: UnitCount, Loose: true, Forms: []string{"pinch", "pinches", "prise", "prisen", "pr", "msp", "messerspitze", "messerspitzen", "snufje", "snufjes", "snuf", "mespunt", "mespuntje", "mespuntjes", "pincée", "pincées", "pizca", "pizcas", "pellizco"}},
	{Code: "dash", Kind: UnitCount, Loose: true, Forms: []string{"dash", "dashes"}},
	{Code: "drop", Kind: UnitCount, Loose: true, Forms: []string{"drop", "drops", "tropfen", "druppel", "druppels", "goutte", "gouttes", "gota", "gotas"}},
	{Code: "splash", Kind: UnitCount, Loose: true, Forms: []string{"splash", "splashes", "schuss", "schuß", "spritzer", "scheutje", "scheutjes", "scheut", "trait", "traits", "chorrito", "chorritos", "chorro"}},
	{Code: "clove", Kind: UnitCount, Trails: true, Suffixes: []string{"zehe", "zehen", "teentje", "teentjes"}, Forms: []string{"clove", "cloves", "zehe", "zehen", "teen", "teentje", "teentjes", "tenen", "gousse", "gousses", "diente", "dientes"}},
	{Code: "piece", Kind: UnitCount, Factor: 1, Forms: []string{"piece", "pieces", "pc", "pcs", "stück", "stücke", "stk", "stck", "st", "stuk", "stuks", "pièce", "pièces", "unité", "unités", "morceau", "morceaux", "pieza", "piezas", "unidad", "unidades", "ud", "uds", "trozo", "trozos"}},
	{Code: "slice", Kind: UnitCount, Forms: []string{"slice", "slices", "scheibe", "scheiben", "sneetje", "sneetjes", "snee", "plak", "plakken", "plakje", "plakjes", "tranche", "tranches", "rebanada", "rebanadas", "loncha", "lonchas", "rodaja", "rodajas"}},
	{Code: "can", Kind: UnitCount, Container: true, Forms: []string{"can", "cans", "tin", "tins", "dose", "dosen", "blik", "blikken", "blikje", "blikjes", "boîte", "boîtes", "bte", "btes", "lata", "latas"}},
	{Code: "jar", Kind: UnitCount, Container: true, Forms: []string{"jar", "jars", "glas", "gläser", "pot", "pots", "potje", "potjes", "bocal", "bocaux", "tarro", "tarros", "frasco", "frascos"}},
	{Code: "pack", Kind: UnitCount, Container: true, Forms: []string{"pack", "packs", "package", "packages", "packet", "packets", "pkg", "pkgs", "pk", "päckchen", "pck", "pkt", "packung", "packungen", "zakje", "zakjes", "pak", "pakje", "pakjes", "sachet", "sachets", "paquet", "paquets", "paquete", "paquetes", "sobre", "sobres"}},
	{Code: "bunch", Kind: UnitCount, Loose: true, Forms: []string{"bunch", "bunches", "bund", "bunde", "bd", "bos", "bosje", "bosjes", "botte", "bottes", "manojo", "manojos", "ramillete"}},
	{Code: "sprig", Kind: UnitCount, Loose: true, Trails: true, Forms: []string{"sprig", "sprigs", "zweig", "zweige", "zweiglein", "takje", "takjes", "tak", "brin", "brins", "branche", "branches", "ramita", "ramitas", "rama", "ramas"}},
	{Code: "stalk", Kind: UnitCount, Trails: true, Forms: []string{"stalk", "stalks", "stange", "stangen", "stängel", "stengel", "stengels", "tige", "tiges"}},
	{Code: "head", Kind: UnitCount, Forms: []string{"head", "heads", "kopf", "köpfe", "krop", "kropje", "kropjes", "tête", "têtes", "cabeza", "cabezas"}},
	{Code: "leaf", Kind: UnitCount, Forms: []string{"leaf", "leaves", "blatt", "blätter", "blad", "blaadje", "blaadjes", "feuille", "feuilles", "hoja", "hojas"}},
	{Code: "handful", Kind: UnitCount, Loose: true, Forms: []string{"handful", "handfuls", "handvoll", "handje", "handjes", "poignée", "poignées", "puñado", "puñados"}},
	{Code: "knob", Kind: UnitCount, Loose: true, Forms: []string{"knob", "knobs", "klontje", "klontjes", "noisette"}},
	{Code: "knob", Kind: UnitCount, Forms: []string{"noix", "nuez"}}, // not alone: "Noix de coco", "Nuez moscada"
	{Code: "stick", Kind: UnitCount, Forms: []string{"stick", "sticks", "palito", "palitos", "stokje", "stokjes"}},
	{Code: "sheet", Kind: UnitCount, Trails: true, Forms: []string{"sheet", "sheets", "vel", "vellen", "velletje", "velletjes", "lámina", "láminas"}},
	{Code: "fillet", Kind: UnitCount, Trails: true, Forms: []string{"fillet", "fillets", "filet", "filets", "filete", "filetes"}},
	{Code: "bottle", Kind: UnitCount, Container: true, Forms: []string{"bottle", "bottles", "flasche", "flaschen", "fles", "flessen", "flesje", "flesjes", "bouteille", "bouteilles", "botella", "botellas"}},
	{Code: "cube", Kind: UnitCount, Forms: []string{"cube", "cubes", "würfel", "blokje", "blokjes", "cubito", "cubitos", "pastilla", "pastillas"}},
	{Code: "bag", Kind: UnitCount, Container: true, Forms: []string{"bag", "bags", "beutel", "btl", "tüte", "tüten", "zak", "zakken", "sac", "bolsa", "bolsas"}},
	{Code: "box", Kind: UnitCount, Container: true, Forms: []string{"box", "boxes", "schachtel", "doos", "doosje", "doosjes", "caja", "cajas"}},
	{Code: "container", Kind: UnitCount, Container: true, Forms: []string{"container", "containers", "tub", "tubs", "becher", "beker", "bekers", "bekertje", "bekertjes", "envase", "envases"}},
	{Code: "glass", Kind: UnitCount, Forms: []string{"glass", "glasses", "verre", "verres", "vaso", "vasos"}},
	{Code: "ball", Kind: UnitCount, Container: true, Forms: []string{"ball", "balls"}},
	{Code: "bar", Kind: UnitCount, Forms: []string{"bar", "bars", "tafel", "tafeln", "tablette", "tablettes", "tableta", "tabletas", "reep", "repen"}},
	{Code: "square", Kind: UnitCount, Forms: []string{"square", "squares", "carré", "carrés"}},
	{Code: "roll", Kind: UnitCount, Container: true, Forms: []string{"roll", "rolls", "rolle", "rollen", "rol", "rollen", "rouleau", "rouleaux"}},
	{Code: "loaf", Kind: UnitCount, Forms: []string{"loaf", "loaves"}},
	{Code: "pod", Kind: UnitCount, Forms: []string{"pod", "pods", "schote", "schoten"}},
	{Code: "ear", Kind: UnitCount, Forms: []string{"ear", "ears"}},
	{Code: "bulb", Kind: UnitCount, Forms: []string{"bulb", "bulbs", "knolle", "knollen", "knol", "knollen", "bulbe", "bulbes"}},
	{Code: "scoop", Kind: UnitCount, Forms: []string{"scoop", "scoops", "kugel", "kugeln", "bolletje", "bolletjes"}},
	{Code: "envelope", Kind: UnitCount, Container: true, Forms: []string{"envelope", "envelopes"}},
	{Code: "dozen", Kind: UnitCount, Factor: 12, Forms: []string{"dozen", "dozens", "doz", "dutzend", "douzaine", "douzaines", "docena", "docenas"}},
	{Code: "cm", Kind: UnitLength, Forms: []string{"cm", "centimeter", "centimeters", "centimetre", "centimetres", "centímetro", "centímetros"}},
	{Code: "inch", Kind: UnitLength, Forms: []string{"inch", "inches"}},
}
