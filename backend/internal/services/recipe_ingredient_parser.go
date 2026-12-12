package services

import (
	"regexp"
	"sort"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"
)

// ------------------------------------------------------------------
// Ingredient parsing
//
// Shared by the structured-data tiers (via dedupeIngredients) and the
// heuristic tier. A line is read as
//
//	[vague words] [amount [range]] [size] [unit] [measure notes] [of] name [remarks]
//
// with the unit from the lexicon (recipe_unit_lexicon.go) and every word
// class below as a table, in en, de, fr, es and nl. A line that writes its
// name first ("Moutarde 2 c. à café") is turned around before it is read.
// ------------------------------------------------------------------

// ParseIngredient reads one ingredient line into amount, unit, name and note.
func ParseIngredient(raw string) RecipeClipIngredient {
	line := cleanIngredientLine(raw)
	res := RecipeClipIngredient{RawText: line}
	if line == "" {
		return res
	}
	toks := tokenizeIngredient(line)
	if k := nameFirstSplit(toks); k > 0 {
		line = line[toks[k].start:] + " " + strings.TrimSpace(line[:toks[k].start])
		toks = tokenizeIngredient(line)
	}
	p := ingParser{line: line, toks: toks}
	i := p.readHead(&res)
	p.readRest(i, &res)
	if res.Name == "" && res.UnitCode != "" && i >= len(toks) {
		// "2 cloves": the unit word was the ingredient.
		res.Name, res.Unit, res.UnitCode = res.Unit, "", ""
	}
	if res.Name == "" && res.Quantity == 0 && res.UnitCode == "" {
		res.Name = line
		p.notes = nil
	}
	res.Note = p.joinNotes()
	return res
}

var (
	leadingBulletRe = regexp.MustCompile(`^[\s\-–—•*▢☐☑✓✔►◦·+]+`)
	lineSpaceRe     = regexp.MustCompile(`[\s\x{00a0}\x{2009}\x{202f}\x{2007}]+`)
)

func cleanIngredientLine(raw string) string {
	s := lineSpaceRe.ReplaceAllString(raw, " ")
	s = strings.ReplaceAll(s, "⁄", "/")
	s = leadingBulletRe.ReplaceAllString(s, "")
	return strings.TrimSpace(s)
}

// ---- tokens ----

type ingTokKind uint8

const (
	tokWord ingTokKind = iota
	tokNum
	tokPunct
)

type ingTok struct {
	kind       ingTokKind
	text       string
	start, end int
	val        float64
	frac       bool // a vulgar fraction character
	integer    bool
}

var vulgarFractions = map[rune]float64{
	'¼': 0.25, '½': 0.5, '¾': 0.75, '⅓': 1.0 / 3, '⅔': 2.0 / 3, '⅛': 0.125, '⅜': 0.375,
	'⅝': 0.625, '⅞': 0.875, '⅕': 0.2, '⅖': 0.4, '⅗': 0.6, '⅘': 0.8, '⅙': 1.0 / 6, '⅚': 5.0 / 6,
}

func tokenizeIngredient(s string) []ingTok {
	var toks []ingTok
	isDigit := func(b byte) bool { return b >= '0' && b <= '9' }
	for i := 0; i < len(s); {
		r, w := utf8.DecodeRuneInString(s[i:])
		switch {
		case unicode.IsSpace(r):
			i += w
		case isDigit(s[i]):
			j := i
			for j < len(s) && isDigit(s[j]) {
				j++
			}
			integer := true
			if j+1 < len(s) && (s[j] == '.' || s[j] == ',') && isDigit(s[j+1]) {
				j++
				for j < len(s) && isDigit(s[j]) {
					j++
				}
				integer = false
			}
			v, _ := strconv.ParseFloat(strings.Replace(s[i:j], ",", ".", 1), 64)
			toks = append(toks, ingTok{kind: tokNum, text: s[i:j], start: i, end: j, val: v, integer: integer})
			i = j
		case vulgarFractions[r] > 0:
			toks = append(toks, ingTok{kind: tokNum, text: s[i : i+w], start: i, end: i + w, val: vulgarFractions[r], frac: true})
			i += w
		case unicode.IsLetter(r):
			j := i + w
			for j < len(s) {
				r2, w2 := utf8.DecodeRuneInString(s[j:])
				if unicode.IsLetter(r2) || unicode.IsMark(r2) || unicode.IsDigit(r2) {
					j += w2
					continue
				}
				if (r2 == '-' || r2 == '\'' || r2 == '’') && j+w2 < len(s) {
					if r3, _ := utf8.DecodeRuneInString(s[j+w2:]); unicode.IsLetter(r3) {
						j += w2
						continue
					}
				}
				break
			}
			j += pluralMarkerLen(s[j:])
			toks = append(toks, ingTok{kind: tokWord, text: s[i:j], start: i, end: j})
			i = j
		default:
			toks = append(toks, ingTok{kind: tokPunct, text: s[i : i+w], start: i, end: i + w})
			i += w
		}
	}
	return toks
}

// pluralMarkerLen is the length of a plural marker glued to a word:
// "Zwiebel(n)", "verre(s)".
func pluralMarkerLen(s string) int {
	for _, m := range []string{"(s)", "(n)", "(e)", "(es)", "(en)", "(er)", "(x)", "(nen)"} {
		if strings.HasPrefix(s, m) {
			return len(m)
		}
	}
	return 0
}

var foldReplacer = strings.NewReplacer(
	"à", "a", "á", "a", "â", "a", "ä", "a", "ã", "a", "ç", "c", "è", "e", "é", "e", "ê", "e", "ë", "e",
	"ì", "i", "í", "i", "î", "i", "ï", "i", "ñ", "n", "ò", "o", "ó", "o", "ô", "o", "ö", "o", "õ", "o",
	"ù", "u", "ú", "u", "û", "u", "ü", "u", "ß", "ss", "’", "'", "œ", "oe",
	"(s)", "", "(n)", "", "(e)", "", "(es)", "", "(en)", "", "(er)", "", "(x)", "", "(nen)", "",
)

// foldWord is a word as the tables key it: lowercase, no accents, no plural marker.
func foldWord(w string) string { return foldReplacer.Replace(strings.ToLower(w)) }

// ---- phrase tables ----

// phraseTable maps written phrases of one or more words to a value. Phrases
// match case-blind, without accents, and with dots optional.
type phraseTable[V any] struct {
	m        map[string]V
	maxWords int
}

func (t *phraseTable[V]) add(form string, v V) {
	var words []string
	for _, tk := range tokenizeIngredient(form) {
		if tk.kind == tokWord {
			words = append(words, foldWord(tk.text))
		} else if tk.text != "." {
			words = append(words, tk.text)
		}
	}
	if len(words) == 0 {
		return
	}
	if t.m == nil {
		t.m = map[string]V{}
	}
	t.m[strings.Join(words, " ")] = v
	if len(words) > t.maxWords {
		t.maxWords = len(words)
	}
}

func wordSet(forms ...string) *phraseTable[bool] {
	t := &phraseTable[bool]{}
	for _, f := range forms {
		t.add(f, true)
	}
	return t
}

// match finds the longest phrase starting at token i and returns its value
// and the index after it (a dot right after the phrase belongs to it).
func (t *phraseTable[V]) match(toks []ingTok, i int) (V, int, bool) {
	var zero V
	if i >= len(toks) || toks[i].kind != tokWord {
		return zero, i, false
	}
	var words []string
	var ends []int
	for j := i; j < len(toks) && len(words) < t.maxWords; j++ {
		tk := toks[j]
		switch {
		case tk.kind == tokWord:
			words = append(words, foldWord(tk.text))
			ends = append(ends, j+1)
		case tk.text == "." && len(words) > 0:
			continue
		case tk.kind == tokPunct && (tk.text == "/" || tk.text == "&") && len(words) > 0:
			words = append(words, tk.text)
			ends = append(ends, j+1)
		default:
			j = len(toks)
		}
	}
	for n := len(words); n > 0; n-- {
		if v, ok := t.m[strings.Join(words[:n], " ")]; ok {
			end := ends[n-1]
			if end < len(toks) && toks[end].text == "." && toks[end].start == toks[end-1].end {
				end++
			}
			return v, end, true
		}
	}
	return zero, i, false
}

func (t *phraseTable[V]) has(toks []ingTok, i int) bool {
	_, _, ok := t.match(toks, i)
	return ok
}

var unitTable = func() *phraseTable[*IngredientUnit] {
	t := &phraseTable[*IngredientUnit]{}
	for i := range IngredientUnits {
		for _, f := range IngredientUnits[i].Forms {
			t.add(f, &IngredientUnits[i])
		}
	}
	return t
}()

// ---- word classes ----

var (
	// vagueWords stand where an amount would: they go to the note.
	vagueWords = wordSet(
		"about", "approx", "approximately", "around", "scant", "heaped", "heaping", "generous", "a generous",
		"some", "a few", "few", "several", "a little", "a bit of", "zest of", "juice of", "the zest of", "the juice of",
		"zest and juice of", "zest and juice", "juice and zest of", "juice and zest", "a few grinds", "a few grinds of", "a few turns of", "a grind of",
		"a few twists of", "quelques tours de", "quelques tours de moulin de", "finely grated zest of", "grated zest of",
		"ca", "circa", "etwa", "ungefähr", "etwas", "einige", "ein paar", "ein wenig", "wenig", "n b", "nach bedarf", "nach belieben", "evtl", "eventuell",
		"environ", "env", "quelques", "un peu", "un peu de", "zeste de", "le zeste de", "jus de", "le jus de",
		"unos", "unas", "aproximadamente", "aprox", "un poco", "un poco de", "unas cuantas", "unos cuantos", "algunas", "algunos",
		"ongeveer", "wat", "een paar", "een beetje", "beetje", "enkele",
	)
	// numberWords are amounts written as words.
	numberWords = func() *phraseTable[float64] {
		t := &phraseTable[float64]{}
		for v, forms := range map[float64][]string{
			0.5: {"half", "a half", "one half", "halbe", "halber", "halbes", "halben", "eine halbe", "ein halber", "ein halbes", "demi", "demie", "un demi", "une demie", "media", "medio", "halve", "een halve"},
			1:   {"one", "eins"},
			2:   {"two", "zwei", "deux", "dos", "twee"},
			3:   {"three", "drei", "trois", "tres", "drie"},
			4:   {"four", "vier", "quatre", "cuatro"},
			5:   {"five", "fünf", "cinq", "cinco", "vijf"},
			6:   {"six", "sechs", "seis", "zes"},
		} {
			for _, f := range forms {
				t.add(f, v)
			}
		}
		return t
	}()
	// articles count as one before a unit: "a pinch", "une gousse".
	articles = wordSet("a", "an", "one", "ein", "eine", "einen", "einem", "einer", "un", "une", "una", "uno", "een")
	// rangeWords join the two ends of a range: "1 to 2", "2 bis 3".
	rangeWords = wordSet("to", "à", "a", "bis", "tot", "-", "–", "—")
	// sizeWords describe the piece, not the product: they go to the note.
	sizeWords = wordSet(
		"large", "small", "medium", "med", "big", "extra-large", "extra large", "x-large", "jumbo", "medium-sized", "small-sized", "large-sized",
		"medium-large", "thumb-sized", "thumb-size", "bite-sized",
		"groß", "große", "großen", "großer", "großes", "klein", "kleine", "kleinen", "kleiner", "kleines",
		"mittelgroß", "mittelgroße", "mittelgroßen", "mittelgroßer", "mittelgroßes", "mittlere", "mittleren", "mittlerer",
		"gros", "grosse", "grosses", "petit", "petite", "petits", "petites", "moyen", "moyenne", "moyens", "moyennes", "beau", "belle", "beaux", "belles",
		"grande", "grandes", "pequeño", "pequeña", "pequeños", "pequeñas", "mediano", "mediana", "medianos", "medianas",
		"groot", "grote", "middelgroot", "middelgrote", "kleintje",
	)
	// postSizeWords follow the noun in fr and es: "ajo pequeño".
	postSizeWords = wordSet(
		"grande", "grandes", "pequeño", "pequeña", "pequeños", "pequeñas", "mediano", "mediana", "medianos", "medianas",
		"gros", "grosse", "grosses", "petit", "petite", "petits", "petites", "moyen", "moyenne", "moyens", "moyennes",
	)
	// levelWords say how full the measure is: "2 TL, gestr.", "1 c. à café rase".
	levelWords = wordSet(
		"heaped", "heaping", "level", "rounded", "packed", "firmly packed", "lightly packed", "loosely packed", "scant", "generous",
		"gestr", "gestrichen", "gestrichene", "gestrichener", "gehäuft", "gehäufte", "gehäufter", "knapp", "knappe", "guter", "gute",
		"rase", "rases", "bombée", "bombées", "bombé", "bombés", "pleine", "pleines", "bien pleine",
		"rasa", "rasas", "colmada", "colmadas", "colmado", "colmados",
		"afgestreken", "gestreken", "ruime", "royale", "flinke", "kleine",
	)
	// linkWords join a unit to its ingredient: "of", "de", "van".
	linkWords = wordSet("of", "de", "d'", "du", "des", "de la", "de l'", "del", "de los", "de las", "van", "von")
	// conjunctions join two ingredients in one name.
	conjunctions = wordSet("and", "or", "and/or", "&", "und", "oder", "et", "ou", "y", "o", "e", "en", "of")
	// leadMods open a name but describe the piece or its state: they go to the note.
	leadMods = wordSet(
		"whole", "ripe", "raw", "uncooked", "good", "good-quality", "good quality", "hot", "cold", "warm", "boiling", "lukewarm", "room-temperature", "room temperature",
		"minced", "chopped", "cubed", "shredded", "grated",
		"kalt", "kalte", "kalten", "kalter", "kaltes", "warme", "warmen", "warmes", "lauwarm", "lauwarme", "lauwarmes", "lauwarmen", "reif", "reife", "reifen",
		"tiède", "tièdes", "bien mûr", "bien mûrs", "mûr", "mûrs", "mûre", "mûres",
		"maduro", "madura", "maduros", "maduras",
		"rijpe", "lauw", "lauwe",
	)
	// unitMods describe the piece only before a unit ("1 whole head garlic",
	// "2 verse blaadjes"); before a name they name the product ("whole cloves").
	unitMods = wordSet("whole", "verse", "hele")
	// adverbs of preparation take the next word with them: "finely chopped".
	prepAdverbs = wordSet(
		"finely", "thinly", "roughly", "coarsely", "freshly", "lightly", "very finely", "very thinly", "fein", "grob", "frisch",
		"finement", "grossièrement", "fijn", "grof", "vers", "recién", "finamente",
	)
	// keepPhrases are products whose names hold a word that is otherwise a
	// remark or a size.
	keepPhrases = wordSet(
		"petits pois", "petit pois", "petit-suisse", "whole milk", "whole wheat", "whole-wheat", "whole grain", "whole-grain", "whole wheat flour",
		"whole cloves", "whole allspice", "whole star anise", "whole peppercorns", "whole black peppercorns", "whole cumin", "whole coriander",
		"whole mustard", "whole fennel", "whole cardamom", "whole nutmeg", "whole chicken", "whole turkey", "whole duck", "whole fish",
		"whole tomatoes", "whole plum tomatoes", "whole peeled tomatoes",
		"hot sauce", "hot dog", "hot dogs", "hot chili", "hot chilli", "hot pepper", "hot peppers", "hot paprika", "hot smoked", "cold brew",
		"chopped tomatoes", "diced tomatoes", "crushed tomatoes", "crushed red pepper", "shredded coconut", "grated coconut", "minced meat",
		"carne picada", "carne molida", "pan rallado", "queso rallado", "coco rallado", "petit beurre",
		"veau haché", "bœuf haché", "boeuf haché", "steak haché", "viande hachée", "porc haché",
		"para cocinar", "para montar", "para guisar", "para asar",
	)
	// remarkWords start the remark at the end of a name: "lemon juiced",
	// "Öl zum Braten", "sel selon goût", "aceite para freír", "zout naar smaak".
	remarkWords = wordSet(
		"to taste", "to serve", "to garnish", "to decorate", "to sprinkle", "to finish", "to dust", "to brush", "to grease", "to fry", "to top",
		"for", "plus", "optional", "divided", "or both", "or a combination", "or similar", "as needed", "if needed", "if desired", "such as", "at room temperature", "or more", "or to taste",
		"chopped", "minced", "diced", "sliced", "grated", "shredded", "peeled", "juiced", "zested", "deseeded", "seeded", "cored", "pitted", "stoned",
		"halved", "quartered", "drained", "rinsed", "softened", "melted", "beaten", "whisked", "trimmed", "cut", "torn", "removed", "smashed",
		"cubed", "julienned", "warmed", "chilled", "thawed", "sifted", "crumbled", "squeezed", "scrubbed", "washed", "finely", "thinly",
		"roughly", "coarsely", "freshly", "lightly", "about", "approximately", "approx", "room temperature",
		"zum", "zur", "für", "nach belieben", "nach bedarf", "nach geschmack", "gehackt", "gewürfelt", "geschnitten", "gerieben", "geraspelt", "geschält",
		"geschmolzen", "zerlassen", "zimmerwarm", "weich", "halbiert", "geviertelt", "abgerieben", "ausgepresst", "entkernt", "zerdrückt", "gepresst",
		"gestiftelt", "gehobelt", "aufgetaut", "aus der mühle", "frisch aus der mühle", "fein", "grob", "frisch gerieben", "frisch gemahlen", "ca", "etwa", "optional", "evtl",
		"pour", "selon", "selon goût", "du moulin", "rassis", "rassie", "facultatif", "facultative", "à température ambiante", "environ", "un peu",
		"haché", "hachée", "hachés", "hachées", "ciselé", "ciselée", "ciselés", "ciselées", "émincé", "émincée", "émincés", "émincées",
		"coupé", "coupée", "coupés", "coupées", "râpé", "râpée", "râpés", "râpées", "pelé", "pelée", "pelés", "pelées",
		"épluché", "épluchée", "épluchés", "épluchées", "fondu", "fondue", "fondus", "fondues", "tiède", "tièdes",
		"ramolli", "ramollie", "ramollis", "ramollies", "mou", "molle", "tamisé", "tamisée", "écrasé", "écrasée", "écrasés", "écrasées",
		"pressé", "pressée", "égoutté", "égouttée", "égouttés", "égouttées", "dénoyauté", "dénoyautée", "dénoyautés", "dénoyautées",
		"taillé", "taillée", "taillés", "taillées", "concassé", "concassée", "battu", "battue", "battus", "battues",
		"para", "al gusto", "a gusto", "c/n", "c n", "cn", "a temperatura ambiente", "opcional", "aproximadamente", "recién",
		"picado", "picada", "picados", "picadas", "cortado", "cortada", "cortados", "cortadas", "rallado", "rallada", "rallados", "ralladas",
		"pelado", "pelada", "pelados", "peladas", "troceado", "troceada", "troceados", "troceadas", "machacado", "machacada", "machacados", "machacadas",
		"derretido", "derretida", "batido", "batida", "batidos", "batidas", "escurrido", "escurrida", "escurridos", "escurridas", "tamizado", "tamizada",
		"voor", "om", "naar smaak", "naar wens", "op kamertemperatuur", "kamertemperatuur", "gesnipperd", "gesnipperde", "gehakt", "gehakte",
		"fijngehakt", "fijngehakte", "fijngesneden", "gesneden", "geraspt", "geraspte", "geperst", "geperste", "geschild", "geschilde",
		"gesmolten", "uitgelekt", "uitgelekte", "in blokjes", "in plakjes", "in stukjes", "in reepjes", "in ringen", "in partjes", "in krullen",
		"in dunne", "in kleine", "in grove", "in halve", "in parten",
	)
)

// ---- the parser ----

type ingNote struct {
	pos  int
	text string
}

type ingParser struct {
	line  string
	toks  []ingTok
	notes []ingNote
}

func (p *ingParser) note(pos int, text string) {
	text = strings.Trim(strings.TrimSpace(text), ",;:-–— ")
	for len(text) > 1 && text[0] == '(' && text[len(text)-1] == ')' && strings.Count(text, "(") == 1 {
		text = strings.TrimSpace(text[1 : len(text)-1])
	}
	if text != "" {
		p.notes = append(p.notes, ingNote{pos, text})
	}
}

// noteToks notes the text of tokens [i, j).
func (p *ingParser) noteToks(i, j int) {
	if i < j && j <= len(p.toks) {
		p.note(p.toks[i].start, p.line[p.toks[i].start:p.toks[j-1].end])
	}
}

func (p *ingParser) joinNotes() string {
	sort.SliceStable(p.notes, func(a, b int) bool { return p.notes[a].pos < p.notes[b].pos })
	parts := make([]string, 0, len(p.notes))
	for _, n := range p.notes {
		parts = append(parts, n.text)
	}
	return strings.Join(parts, ", ")
}

func isPunct(t ingTok, chars string) bool {
	return t.kind == tokPunct && strings.Contains(chars, t.text)
}

// readAmount reads a number: "2", "1.5", "1,5", "1/2", "½", "1½", "1 1/2", "1-1/2".
func readAmount(toks []ingTok, i int) (float64, int, bool) {
	if i >= len(toks) || toks[i].kind != tokNum {
		return 0, i, false
	}
	t := toks[i]
	if t.frac || !t.integer {
		return t.val, i + 1, true
	}
	j := i + 1
	num := func(k int) bool { return k < len(toks) && toks[k].kind == tokNum && toks[k].integer }
	slash := func(k int) bool { return k < len(toks) && isPunct(toks[k], "/") }
	switch {
	case slash(j) && num(j+1) && toks[j+1].val != 0:
		return t.val / toks[j+1].val, j + 2, true
	case j < len(toks) && toks[j].kind == tokNum && toks[j].frac:
		return t.val + toks[j].val, j + 1, true
	case num(j) && slash(j+1) && num(j+2) && toks[j].val < toks[j+2].val:
		return t.val + toks[j].val/toks[j+2].val, j + 3, true
	case j < len(toks) && isPunct(toks[j], "-") && toks[j].start == t.end && num(j+1) && slash(j+2) && num(j+3) && toks[j+1].val < toks[j+3].val:
		return t.val + toks[j+1].val/toks[j+3].val, j + 4, true
	}
	return t.val, j, true
}

// readQuantity reads an amount and an optional range: "1-2", "1 to 2", "1 à 2".
func readQuantity(toks []ingTok, i int) (lo, hi float64, end int, ok bool) {
	lo, end, ok = readAmount(toks, i)
	if !ok {
		return 0, 0, i, false
	}
	if _, j, isSep := rangeWords.match(toks, end); isSep || (end < len(toks) && isPunct(toks[end], "-–—")) {
		if !isSep {
			j = end + 1
		}
		if v, k, ok2 := readAmount(toks, j); ok2 && v > lo {
			return lo, v, k, true
		}
	}
	return lo, 0, end, true
}

// readMeasure reads amounts with a mass, volume or length unit: "400g",
// "2lb 4oz", "10fl oz". It returns the index after the last one.
func readMeasure(toks []ingTok, i int) (int, bool) {
	end := i
	for {
		_, _, j, ok := readQuantity(toks, end)
		if !ok {
			break
		}
		u, k, ok := unitTable.match(toks, j)
		if !ok || u.Kind == UnitCount {
			break
		}
		end = k
	}
	return end, end > i
}

// lengthMeasure reads a length written before a piece: "2-inch", "5 cm".
func lengthMeasure(toks []ingTok, i int) (int, bool) {
	_, j, ok := readAmount(toks, i)
	if !ok {
		return i, false
	}
	if j < len(toks) && isPunct(toks[j], "-") && toks[j].start == toks[j-1].end {
		j++
	}
	if u, e, ok := unitTable.match(toks, j); ok && u.Kind == UnitLength {
		return e, true
	}
	return i, false
}

// closeParen returns the index of the token closing the bracket at i.
func closeParen(toks []ingTok, i int) int {
	depth := 0
	for j := i; j < len(toks); j++ {
		switch {
		case isPunct(toks[j], "(["):
			depth++
		case isPunct(toks[j], ")]"):
			depth--
			if depth == 0 {
				return j
			}
		}
	}
	return len(toks) - 1
}

// noteParen notes the inside of the bracket at i and returns the index after it.
func (p *ingParser) noteParen(i int) int {
	j := closeParen(p.toks, i)
	if j > i+1 {
		end := p.toks[j].start
		if !isPunct(p.toks[j], ")]") {
			end = p.toks[j].end
		}
		p.note(p.toks[i].start, p.line[p.toks[i].end:end])
	}
	return j + 1
}

// readHead reads everything before the name and returns where the name starts.
func (p *ingParser) readHead(res *RecipeClipIngredient) int {
	toks := p.toks
	i := 0
	for {
		_, j, ok := vagueWords.match(toks, i)
		if !ok {
			break
		}
		k := j
		if _, _, isLink := linkWords.match(toks, k-1); isLink && k-1 > i {
			k--
		}
		p.noteToks(i, k)
		i = j
	}

	amountAt := i
	if lo, hi, j, ok := readQuantity(toks, i); ok {
		res.Quantity, res.QuantityMax, i = lo, hi, j
		if i < len(toks) && toks[i].kind == tokWord && (foldWord(toks[i].text) == "a" || foldWord(toks[i].text) == "an") {
			i++ // "½ a lemon"
		}
	} else if v, j, ok := numberWords.match(toks, i); ok {
		res.Quantity, i = v, j
	} else if _, j, ok := articles.match(toks, i); ok && p.unitAhead(j) {
		res.Quantity, i = 1, j
	}

	// "3 x 135g cans", "1 x 400g tin of"
	if res.Quantity > 0 && i < len(toks) && (foldWord(toks[i].text) == "x" || toks[i].text == "×") {
		if mEnd, ok := readMeasure(toks, i+1); ok {
			if u, k, ok := unitTable.match(toks, mEnd); ok && u.Kind == UnitCount && k < len(toks) {
				p.noteToks(i+1, mEnd)
				p.setUnit(res, u, mEnd, k)
				return p.readAfterUnit(k)
			}
		}
	}

	for i < len(toks) {
		if isPunct(toks[i], "([") {
			i = p.noteParen(i)
			continue
		}
		if _, j, ok := sizeWords.match(toks, i); ok && !keepPhrases.has(toks, i) {
			p.noteToks(i, j)
			i = j
			continue
		}
		if _, j, ok := levelWords.match(toks, i); ok && res.Quantity > 0 && p.unitAhead(j) {
			p.noteToks(i, j)
			i = j
			continue
		}
		if e, ok := lengthMeasure(toks, i); ok && p.unitAhead(e) {
			// "a 2-inch knob", "1 5cm piece": the size of the piece.
			p.noteToks(i, e)
			i = e
			continue
		}
		if _, j, ok := unitMods.match(toks, i); ok && p.unitAhead(j) {
			p.noteToks(i, j)
			i = j
			continue
		}
		if _, j, ok := leadMods.match(toks, i); ok && res.Quantity > 0 && !keepPhrases.has(toks, i) && p.unitAhead(j) {
			p.noteToks(i, j)
			i = j
			continue
		}
		break
	}

	u, j, ok := unitTable.match(toks, i)
	if !ok || j >= len(toks) || (res.Quantity == 0 && !u.Loose) {
		return i
	}
	if res.Quantity > 0 && amountAt < i && (u.Kind == UnitMass || u.Kind == UnitVolume) {
		// "400g can chickpeas", "14 oz / 400g can": the measure tells the
		// container's size.
		mEnd := j
		for mEnd < len(toks) && isPunct(toks[mEnd], "/") {
			e, ok := readMeasure(toks, mEnd+1)
			if !ok {
				break
			}
			mEnd = e
		}
		if c, k, ok := unitTable.match(toks, mEnd); ok && c.Container && k < len(toks) {
			p.noteToks(amountAt, mEnd)
			res.Quantity, res.QuantityMax = 1, 0
			p.setUnit(res, c, mEnd, k)
			return p.readAfterUnit(k)
		}
	}
	p.setUnit(res, u, i, j)
	return p.readAfterUnit(j)
}

func (p *ingParser) setUnit(res *RecipeClipIngredient, u *IngredientUnit, i, j int) {
	res.Unit = strings.TrimSuffix(p.line[p.toks[i].start:p.toks[j-1].end], ".")
	res.UnitCode = u.Code
	if u.Code == "fillet" && pouredAfter(p.toks, j) {
		res.UnitCode = "splash" // "un filet d'huile d'olive"
	}
}

// pouredAfter says whether a liquid follows at i ("de jus de citron",
// "d'huile"): a filet of a liquid is a splash, not a fillet.
func pouredAfter(toks []ingTok, i int) bool {
	if _, j, ok := linkWords.match(toks, i); ok {
		i = j
	}
	if i >= len(toks) || toks[i].kind != tokWord {
		return false
	}
	w := foldWord(toks[i].text)
	for _, pre := range []string{"d'", "l'"} {
		w = strings.TrimPrefix(w, pre)
	}
	return liquids[w]
}

var liquids = map[string]bool{
	"huile": true, "vinaigre": true, "jus": true, "citron": true, "creme": true, "lait": true, "sirop": true, "miel": true,
	"eau": true, "sauce": true, "vin": true, "cognac": true, "rhum": true, "aceite": true, "vinagre": true, "zumo": true,
}

// unitAhead says whether a unit follows at i, after any size words.
func (p *ingParser) unitAhead(i int) bool {
	for {
		if _, j, ok := sizeWords.match(p.toks, i); ok {
			i = j
			continue
		}
		if _, j, ok := levelWords.match(p.toks, i); ok {
			i = j
			continue
		}
		if e, ok := lengthMeasure(p.toks, i); ok {
			i = e
			continue
		}
		break
	}
	_, j, ok := unitTable.match(p.toks, i)
	return ok && j < len(p.toks)
}

// readAfterUnit reads the measure notes after a unit and its linking word.
func (p *ingParser) readAfterUnit(i int) int {
	toks := p.toks
	for i < len(toks) {
		t := toks[i]
		switch {
		case isPunct(t, "(["):
			i = p.noteParen(i)
			continue
		case isPunct(t, "/"):
			if e, ok := readMeasure(toks, i+1); ok {
				p.noteToks(i+1, e)
				i = e
				continue
			}
		case isPunct(t, "+") || (t.kind == tokWord && foldWord(t.text) == "plus"):
			if e, ok := readMeasure(toks, i+1); ok {
				p.noteToks(i, e)
				i = e
				continue
			}
		case isPunct(t, ","):
			if levelWords.has(toks, i+1) {
				i++
				continue
			}
		}
		if _, j, ok := levelWords.match(toks, i); ok && j < len(toks) {
			p.noteToks(i, j)
			i = j
			continue
		}
		break
	}
	if _, j, ok := linkWords.match(toks, i); ok && j < len(toks) {
		i = j
	}
	return i
}

// readRest splits what follows the head into the name and its remarks.
func (p *ingParser) readRest(i int, res *RecipeClipIngredient) {
	toks := p.toks
	// Brackets anywhere are remarks; so is everything after a spaced dash.
	var kept []ingTok
	for k := i; k < len(toks); k++ {
		t := toks[k]
		if isPunct(t, "([") {
			if isGrade(toks, k+1) {
				// "Weizenmehl (Type 405)": the grade is part of the product.
				c := closeParen(toks, k)
				kept = append(kept, toks[k+1:c]...)
				k = c
				continue
			}
			k = p.noteParen(k) - 1
			continue
		}
		if isPunct(t, "-–—") && k > i && k+1 < len(toks) && t.start > toks[k-1].end && toks[k+1].start > t.end {
			p.note(t.start, p.line[toks[k+1].start:])
			break
		}
		kept = append(kept, t)
	}
	// Comma segments: the first is the name, unless the next ones continue
	// a list of alternatives ("wine, sherry, or mirin").
	var segs [][]ingTok
	var seps []ingTok // seps[k] is the comma before segs[k]
	cur := []ingTok{}
	sep := ingTok{}
	for _, t := range kept {
		if isPunct(t, ",;") {
			segs, seps = append(segs, cur), append(seps, sep)
			cur, sep = []ingTok{}, t
			continue
		}
		cur = append(cur, t)
	}
	segs, seps = append(segs, cur), append(seps, sep)
	for len(segs) > 0 && len(segs[0]) == 0 {
		segs, seps = segs[1:], seps[1:]
	}
	if len(segs) == 0 {
		return
	}
	nameSegs := 1
	for k := 1; k < len(segs); k++ {
		s := segs[k]
		if len(s) == 0 || remarkWords.has(s, 0) || vagueWords.has(s, 0) {
			break
		}
		if _, j, ok := conjunctions.match(s, 0); ok && j < len(s) && !remarkWords.has(s, j) && !vagueWords.has(s, j) {
			nameSegs = k + 1
		}
	}
	if nameSegs == 1 && len(segs) > 1 && len(segs[0]) == 1 && len(segs[1]) > 1 && isAdjective(segs[0][0].text) && !remarkWords.has(segs[1], 0) {
		nameSegs = 2 // "boneless, skinless chicken breasts"
	}
	var name []ingTok
	for k, s := range segs {
		if k < nameSegs {
			if k > 0 {
				name = append(name, seps[k])
			}
			name = append(name, s...)
		} else if len(s) > 0 {
			p.note(s[0].start, p.spanText(s))
		}
	}
	res.Name = p.readName(name, res)
}

// spanText is the text of toks as written, with a single space where a
// bracket was taken out between two of them.
func (p *ingParser) spanText(toks []ingTok) string {
	var b strings.Builder
	for k, t := range toks {
		if k > 0 {
			prev := toks[k-1]
			switch gap := p.line[prev.end:t.start]; {
			case gap == "":
			case strings.TrimSpace(gap) == "" && prev.text == "-" && k >= 2 && toks[k-2].end == prev.start:
				// "Sauerkirsch- Konfitüre": a word broken at its hyphen.
			case strings.TrimSpace(gap) == "":
				b.WriteString(gap)
			default:
				b.WriteByte(' ')
			}
		}
		b.WriteString(p.line[t.start:t.end])
	}
	return b.String()
}

// unitSuffix splits a compound noun that ends in a unit ("Knoblauchzehe(n)")
// into its stem and the unit as written.
func unitSuffix(word string) (*IngredientUnit, string, string) {
	bare := word[:len(word)-pluralMarkerLen(word[max(0, strings.LastIndex(word, "(")):])]
	lower := strings.ToLower(bare)
	for i := range IngredientUnits {
		for _, suf := range IngredientUnits[i].Suffixes {
			if len(lower) > len(suf)+2 && strings.HasSuffix(lower, suf) {
				cut := len(bare) - len(suf)
				return &IngredientUnits[i], bare[:cut], word[cut:]
			}
		}
	}
	return nil, "", ""
}

var gradeRe = regexp.MustCompile(`^T\d+$`)

// isGrade says whether a flour grade starts at i: "Type 405", "Typ 480", "T45".
func isGrade(toks []ingTok, i int) bool {
	if i >= len(toks) || toks[i].kind != tokWord {
		return false
	}
	w := foldWord(toks[i].text)
	if w != "type" && w != "typ" && !gradeRe.MatchString(toks[i].text) {
		return false
	}
	for j := i + 1; j < len(toks) && !isPunct(toks[j], ")]"); j++ {
		if conjunctions.has(toks, j) {
			return false // "Type 405 oder Type 550" is a choice, so a remark
		}
	}
	return true
}

// isModifier says whether the word at i only describes the piece ("whole cloves").
func isModifier(toks []ingTok, i int) bool {
	return unitMods.has(toks, i) || leadMods.has(toks, i) || sizeWords.has(toks, i)
}

func isSizeCode(w string) bool {
	switch w {
	case "S", "M", "L", "XL":
		return true
	}
	return false
}

func isAdjective(w string) bool {
	w = strings.ToLower(w)
	return strings.HasSuffix(w, "less") || strings.HasSuffix(w, "ed")
}

// readName takes the remarks off both ends of a name.
func (p *ingParser) readName(name []ingTok, res *RecipeClipIngredient) string {
	n := 0
	for n < len(name) {
		if keepPhrases.has(name, n) {
			break
		}
		if _, j, ok := prepAdverbs.match(name, n); ok && j < len(name) && name[j].kind == tokWord {
			p.note(name[n].start, p.line[name[n].start:name[j].end])
			n = j + 1
			continue
		}
		if _, j, ok := sizeWords.match(name, n); ok && j < len(name) {
			p.note(name[n].start, p.line[name[n].start:name[j-1].end])
			n = j
			continue
		}
		if _, j, ok := leadMods.match(name, n); ok && j < len(name) {
			p.note(name[n].start, p.line[name[n].start:name[j-1].end])
			n = j
			continue
		}
		if res.UnitCode != "" && n == 0 {
			if _, j, ok := linkWords.match(name, n); ok && j < len(name) {
				n = j
				continue
			}
		}
		break
	}
	end := len(name)
	for m := n + 1; m < len(name); m++ {
		if name[m].kind != tokWord || !remarkWords.has(name, m) {
			continue
		}
		if conjunctions.has(name, m-1) || keepPhrases.has(name, m-1) || keepPhrases.has(name, m) {
			continue
		}
		p.note(name[m].start, p.spanText(name[m:]))
		end = m
		break
	}
	for end-1 > n && name[end-1].kind == tokPunct && !isPunct(name[end-1], "®™") {
		end--
	}
	for k := n + 1; k < end; k++ {
		// "aardappel sterretjes 450 g": a second measure at the end is a remark.
		if name[k].kind == tokNum {
			if e, ok := readMeasure(name, k); ok && e == end {
				p.note(name[k].start, p.spanText(name[k:end]))
				end = k
			}
			break
		}
	}
	if end-1 > n && isSizeCode(name[end-1].text) {
		// "1 huevo M": the egg size.
		p.note(name[end-1].start, name[end-1].text)
		end--
	}
	if res.UnitCode == "" && end-1 > n {
		// "6 garlic cloves", "Fresh rosemary sprigs": the unit trails the name.
		if u, _, ok := unitTable.match(name, end-1); ok && u.Trails && !(end-2 == n && isModifier(name, n)) {
			res.Unit, res.UnitCode = name[end-1].text, u.Code
			end--
		}
	}
	if res.UnitCode == "" && end-1 == n {
		// "3 Knoblauchzehen": the unit ends a compound noun.
		if u, stem, unit := unitSuffix(name[n].text); u != nil {
			res.Unit, res.UnitCode = unit, u.Code
			return stem
		}
	}
	if end-1 > n && postSizeWords.has(name, end-1) && !keepPhrases.has(name, end-2) {
		p.note(name[end-1].start, name[end-1].text)
		end--
	}
	if n >= end {
		return ""
	}
	text := p.spanText(name[n:end])
	if res.UnitCode != "" {
		for _, pre := range []string{"d'", "d’", "D'", "D’", "l'", "l’"} {
			text = strings.TrimPrefix(text, pre)
		}
	}
	return strings.TrimSpace(strings.Trim(text, ",;:-–— "))
}

// nameFirstSplit finds where a name-first line's amount starts ("Lardons
// 125 g", "Moutarde 2 c. à café"), or 0 when the line starts with its amount.
func nameFirstSplit(toks []ingTok) int {
	if len(toks) < 2 || toks[0].kind != tokWord || vagueWords.has(toks, 0) || numberWords.has(toks, 0) || articles.has(toks, 0) {
		return 0
	}
	if u, _, ok := unitTable.match(toks, 0); ok && u.Loose {
		return 0
	}
	for k := 1; k < len(toks); k++ {
		if toks[k].kind != tokNum {
			continue
		}
		if prev := foldWord(toks[k-1].text); toks[k-1].kind != tokWord || prev == "type" || prev == "typ" || prev == "t" || prev == "nr" || prev == "no" || prev == "size" || prev == "grosse" {
			return 0
		}
		_, _, j, _ := readQuantity(toks, k)
		if _, e, ok := unitTable.match(toks, j); ok {
			j = e
		}
		if j < len(toks) && isPunct(toks[j], "([") {
			j = closeParen(toks, j) + 1
		}
		if j >= len(toks) {
			return k
		}
		return 0
	}
	return 0
}
