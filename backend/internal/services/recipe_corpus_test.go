package services

import (
	"compress/gzip"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"testing"
	"time"
	"unicode"
)

// The recipe import corpus: saved pages from the biggest recipe sites and
// blogs in en, de, fr, es and nl, each with hand-checked gold of what a
// person sees on the page (testdata/recipes/gold). The pages are other
// people's work and are not in the repo: they are read from
// RECIPE_CORPUS_DIR (recipeCorpusDir).
// TestRecipeCorpus scores the importer field by field against that gold and
// holds every score at or above testdata/recipes/floors.json. Floors only go
// up: raise them when the importer gets better, never lower them.
//
// RECIPE_CORPUS_REPORT=<file> writes the scores and every miss as JSON;
// RECIPE_CORPUS_VERBOSE=1 logs the misses; RECIPE_CORPUS_DUMP=<dir> writes
// what the importer made of each page.

type corpusEntry struct {
	ID       string `json:"id"`
	Site     string `json:"site"`
	Lang     string `json:"lang"`
	Tags     string `json:"tags"`
	URL      string `json:"url"`
	FinalURL string `json:"final_url"`
	File     string `json:"file"`
	Blocked  bool   `json:"blocked"`
}

type goldIngredient struct {
	Raw       string   `json:"raw"`
	Amount    *float64 `json:"amount"`
	AmountMax *float64 `json:"amount_max"`
	Unit      string   `json:"unit"`
	Name      string   `json:"name"`
	Note      string   `json:"note"`
	Section   string   `json:"section"`
}

type goldRecipe struct {
	ID           string           `json:"id"`
	IsRecipe     bool             `json:"is_recipe"`
	Title        string           `json:"title"`
	Servings     *float64         `json:"servings"`
	PrepMinutes  *int             `json:"prep_minutes"`
	CookMinutes  *int             `json:"cook_minutes"`
	TotalMinutes *int             `json:"total_minutes"`
	Ingredients  []goldIngredient `json:"ingredients"`
	Steps        []string         `json:"steps"`
	Images       []string         `json:"images"`
}

// scoredIngredient is what the person ends up with for one line, read from
// the importer's answer.
type scoredIngredient struct {
	Raw       string
	Amount    *float64
	AmountMax *float64
	Unit      string
	Name      string
	Note      string
	Section   string
}

func scoredIngredientOf(ing RecipeClipIngredient) scoredIngredient {
	s := scoredIngredient{Raw: ing.RawText, Unit: ing.UnitCode, Name: ing.Name, Note: ing.Note, Section: ing.Section}
	if s.Unit == "" {
		s.Unit = corpusUnitCode(ing.Unit)
	}
	if ing.Quantity > 0 {
		q := ing.Quantity
		s.Amount = &q
	}
	if ing.QuantityMax > 0 {
		q := ing.QuantityMax
		s.AmountMax = &q
	}
	return s
}

// tally counts hits over a denominator.
type tally struct{ hit, n float64 }

func (t *tally) add(ok bool) {
	t.n++
	if ok {
		t.hit++
	}
}
func (t *tally) addFrac(f float64) { t.n++; t.hit += f }
func (t tally) rate() float64 {
	if t.n == 0 {
		return 1
	}
	return t.hit / t.n
}

type corpusScores struct {
	metrics map[string]*tally
	misses  []string
}

func newCorpusScores() *corpusScores { return &corpusScores{metrics: map[string]*tally{}} }

func (c *corpusScores) m(name string) *tally {
	t, ok := c.metrics[name]
	if !ok {
		t = &tally{}
		c.metrics[name] = t
	}
	return t
}

func (c *corpusScores) miss(format string, args ...any) {
	c.misses = append(c.misses, fmt.Sprintf(format, args...))
}

func loadCorpusPage(t *testing.T, dir string, e corpusEntry) string {
	t.Helper()
	f, err := os.Open(filepath.Join(dir, e.File))
	if err != nil {
		t.Fatalf("%s: %v", e.ID, err)
	}
	defer f.Close()
	zr, err := gzip.NewReader(f)
	if err != nil {
		t.Fatalf("%s: %v", e.ID, err)
	}
	b, err := io.ReadAll(zr)
	if err != nil {
		t.Fatalf("%s: %v", e.ID, err)
	}
	return string(b)
}

// recipeCorpusDir is the folder holding the third-party material the eval
// tests read (D-45): pages/<id>.html.gz, captions/text/<id>.txt and posts/
// as the services answered. It is not in the repo; RECIPE_CORPUS_DIR names
// it (on the build server ~/mitlist-build/corpus/recipes). Without it the
// test skips.
func recipeCorpusDir(t *testing.T) string {
	t.Helper()
	dir := os.Getenv("RECIPE_CORPUS_DIR")
	if dir == "" {
		t.Skip("RECIPE_CORPUS_DIR is not set: the saved third-party pages, captions and posts live outside the repo (testdata/recipes/README.md)")
	}
	return dir
}

func TestRecipeCorpus(t *testing.T) {
	pagesDir := recipeCorpusDir(t)
	dir := filepath.Join("testdata", "recipes")
	var entries []corpusEntry
	readJSONFile(t, filepath.Join(dir, "corpus.json"), &entries)
	floors := map[string]float64{}
	readJSONFile(t, filepath.Join(dir, "floors.json"), &floors)

	svc := &RecipeScrapingService{}
	all := newCorpusScores()
	byLang := map[string]*corpusScores{}
	bySplit := map[string]*corpusScores{}
	var durations []time.Duration
	pages := 0
	for _, e := range entries {
		if e.Blocked || e.File == "" {
			continue
		}
		goldPath := filepath.Join(dir, "gold", e.ID+".json")
		if _, err := os.Stat(goldPath); err != nil {
			continue
		}
		var gold goldRecipe
		readJSONFile(t, goldPath, &gold)
		html := loadCorpusPage(t, pagesDir, e)
		pageURL := e.FinalURL
		if pageURL == "" {
			pageURL = e.URL
		}
		start := time.Now()
		got, err := svc.scrapeHTML(html, pageURL)
		durations = append(durations, time.Since(start))
		pages++
		if dir := os.Getenv("RECIPE_CORPUS_DUMP"); dir != "" && got != nil {
			if b, err := json.MarshalIndent(got, "", "  "); err == nil {
				_ = os.WriteFile(filepath.Join(dir, e.ID+".json"), b, 0o644)
			}
		}
		lang := byLang[e.Lang]
		if lang == nil {
			lang = newCorpusScores()
			byLang[e.Lang] = lang
		}
		split := corpusSplit(e.ID)
		if bySplit[split] == nil {
			bySplit[split] = newCorpusScores()
		}
		for _, s := range []*corpusScores{all, lang, bySplit[split]} {
			scoreCorpusPage(s, e, gold, got, err)
		}
	}
	if pages == 0 {
		t.Fatal("no corpus pages with gold")
	}
	sort.Slice(durations, func(i, j int) bool { return durations[i] < durations[j] })
	for k, v := range bySplit {
		byLang[k] = v
	}
	t.Log("\n" + corpusScoreboard(all, byLang, pages, durations))
	if os.Getenv("RECIPE_CORPUS_VERBOSE") != "" {
		for _, m := range all.misses {
			t.Log(m)
		}
	}
	if path := os.Getenv("RECIPE_CORPUS_REPORT"); path != "" {
		scores := map[string]float64{}
		for k, v := range all.metrics {
			scores[k] = math.Round(v.rate()*10000) / 10000
		}
		out, _ := json.MarshalIndent(map[string]any{"pages": pages, "scores": scores, "misses": all.misses}, "", " ")
		if err := os.WriteFile(path, out, 0o644); err != nil {
			t.Errorf("report: %v", err)
		}
	}
	for k, floor := range floors {
		v, ok := all.metrics[k]
		if !ok {
			t.Errorf("floor %s: metric not measured", k)
			continue
		}
		if v.rate() < floor-1e-9 {
			t.Errorf("%s = %.4f, below its floor %.4f", k, v.rate(), floor)
		}
	}
}

func corpusScoreboard(all *corpusScores, byLang map[string]*corpusScores, pages int, durations []time.Duration) string {
	names := make([]string, 0, len(all.metrics))
	for k := range all.metrics {
		names = append(names, k)
	}
	sort.Strings(names)
	langs := []string{"en", "de", "fr", "es", "nl", "tune", "hold"}
	var b strings.Builder
	fmt.Fprintf(&b, "recipe corpus: %d pages, parse median %v p95 %v\n", pages,
		durations[len(durations)/2], durations[len(durations)*95/100])
	fmt.Fprintf(&b, "%-20s %7s %6s", "metric", "all", "n")
	for _, l := range langs {
		fmt.Fprintf(&b, " %6s", l)
	}
	b.WriteString("\n")
	for _, k := range names {
		v := all.metrics[k]
		fmt.Fprintf(&b, "%-20s %7.4f %6.0f", k, v.rate(), v.n)
		for _, l := range langs {
			if s := byLang[l]; s != nil && s.metrics[k] != nil {
				fmt.Fprintf(&b, " %6.3f", s.metrics[k].rate())
			} else {
				fmt.Fprintf(&b, " %6s", "-")
			}
		}
		b.WriteString("\n")
	}
	return b.String()
}

func scoreCorpusPage(s *corpusScores, e corpusEntry, gold goldRecipe, got *RecipeClipResponse, err error) {
	if !gold.IsRecipe {
		rejected := err != nil || got == nil || len(got.Ingredients) == 0
		s.m("non_recipe_rejected").add(rejected)
		if !rejected {
			s.miss("%s: not a recipe, but imported %q", e.ID, got.Title)
		}
		return
	}
	ok := err == nil && got != nil
	s.m("page_imported").add(ok)
	if !ok {
		s.miss("%s: no recipe: %v", e.ID, err)
		got = &RecipeClipResponse{}
	}

	titleOK := normText(got.Title) == normText(gold.Title)
	s.m("title").add(titleOK)
	if !titleOK {
		s.miss("%s: title %q, want %q", e.ID, got.Title, gold.Title)
	}
	var servings *float64
	if got.Servings != nil {
		servings = firstNumber(*got.Servings)
		if got.ServingsCount != nil {
			c := float64(*got.ServingsCount)
			servings = &c
		}
	}
	servOK := floatPtrEqual(servings, gold.Servings)
	s.m("servings").add(servOK)
	if !servOK {
		s.miss("%s: servings %s from %q, want %s", e.ID, fmtFloatPtr(servings), showStr(got.Servings), fmtFloatPtr(gold.Servings))
	}
	prepOK := intPtrEqual(got.PrepTimeMinutes, gold.PrepMinutes)
	cookOK := intPtrEqual(got.CookTimeMinutes, gold.CookMinutes)
	s.m("time_prep").add(prepOK)
	s.m("time_cook").add(cookOK)
	s.m("time_total").add(intPtrEqual(got.TotalMinutes, gold.TotalMinutes))
	if !prepOK || !cookOK {
		s.miss("%s: prep/cook %s/%s, want %s/%s", e.ID, fmtIntPtr(got.PrepTimeMinutes), fmtIntPtr(got.CookTimeMinutes), fmtIntPtr(gold.PrepMinutes), fmtIntPtr(gold.CookMinutes))
	}
	if len(gold.Images) > 0 {
		imgOK := got.ImageURL != nil && imageMatches(*got.ImageURL, gold.Images)
		s.m("image").add(imgOK)
		if !imgOK {
			s.miss("%s: image %q, want one of %v", e.ID, showStr(got.ImageURL), gold.Images)
		}
	}
	scoreCorpusIngredients(s, e, gold.Ingredients, got.Ingredients)
	scoreCorpusSteps(s, e, gold.Steps, got.InstructionsMD)
}

func scoreCorpusIngredients(s *corpusScores, e corpusEntry, gold []goldIngredient, got []RecipeClipIngredient) {
	pred := make([]scoredIngredient, len(got))
	for i, g := range got {
		pred[i] = scoredIngredientOf(g)
	}
	match := alignIngredients(gold, pred)
	matched := 0
	for gi, pi := range match {
		g := gold[gi]
		if pi < 0 {
			for _, k := range []string{"ing_line_recall", "ing_amount", "ing_unit", "ing_name", "ing_note", "ing_section", "ing_line_exact"} {
				s.m(k).add(false)
			}
			s.m("ing_name_tokens").addFrac(0)
			if g.AmountMax != nil {
				s.m("ing_range").add(false)
			}
			if g.Note != "" {
				s.m("ing_note_found").add(false)
			}
			s.miss("%s: ingredient missing: %q", e.ID, g.Raw)
			continue
		}
		matched++
		p := pred[pi]
		amountOK := floatPtrEqual(p.Amount, g.Amount)
		unitOK := p.Unit == g.Unit
		nameOK := normText(p.Name) == normText(g.Name)
		s.m("ing_line_recall").add(true)
		s.m("ing_amount").add(amountOK)
		s.m("ing_unit").add(unitOK)
		s.m("ing_name").add(nameOK)
		s.m("ing_name_tokens").addFrac(tokenF1(p.Name, g.Name))
		s.m("ing_note").add(normText(p.Note) == normText(g.Note))
		s.m("ing_section").add(normText(p.Section) == normText(g.Section))
		if g.AmountMax != nil {
			s.m("ing_range").add(floatPtrEqual(p.AmountMax, g.AmountMax))
		}
		if g.Note != "" {
			s.m("ing_note_found").add(p.Note != "")
		}
		exact := amountOK && unitOK && nameOK
		s.m("ing_line_exact").add(exact)
		if !exact {
			s.miss("%s: %q -> amount %s unit %q name %q; want %s %q %q", e.ID, g.Raw,
				fmtFloatPtr(p.Amount), p.Unit, p.Name, fmtFloatPtr(g.Amount), g.Unit, g.Name)
		}
	}
	for i := range pred {
		s.m("ing_line_precision").add(i < matched)
	}
}

// alignIngredients pairs each gold line with the predicted line whose raw
// text is most alike (token F1 at least one half), best pairs first.
func alignIngredients(gold []goldIngredient, pred []scoredIngredient) []int {
	type pair struct {
		g, p int
		sim  float64
	}
	var pairs []pair
	for gi, g := range gold {
		for pi, p := range pred {
			if sim := tokenF1(g.Raw, p.Raw); sim >= 0.5 {
				pairs = append(pairs, pair{gi, pi, sim})
			}
		}
	}
	sort.SliceStable(pairs, func(i, j int) bool {
		if pairs[i].sim != pairs[j].sim {
			return pairs[i].sim > pairs[j].sim
		}
		return absInt(pairs[i].g-pairs[i].p) < absInt(pairs[j].g-pairs[j].p)
	})
	match := make([]int, len(gold))
	for i := range match {
		match[i] = -1
	}
	used := make([]bool, len(pred))
	for _, pr := range pairs {
		if match[pr.g] >= 0 || used[pr.p] {
			continue
		}
		match[pr.g] = pr.p
		used[pr.p] = true
	}
	return match
}

func scoreCorpusSteps(s *corpusScores, e corpusEntry, gold []string, instructionsMD string) {
	// The app splits the imported method on line breaks, one step per line.
	var pred []string
	for _, line := range strings.Split(instructionsMD, "\n") {
		if t := strings.TrimSpace(line); t != "" {
			pred = append(pred, t)
		}
	}
	countOK := len(pred) == len(gold)
	s.m("steps_count").add(countOK)
	if !countOK {
		s.miss("%s: %d steps, want %d", e.ID, len(pred), len(gold))
	}
	s.m("steps_text").addFrac(tokenF1(strings.Join(pred, " "), strings.Join(gold, " ")))
}

// corpusSplit puts every page whose id ends in an even number in the
// holdout: rules tuned on the other pages must hold there too.
func corpusSplit(id string) string {
	if n, err := strconv.Atoi(id[strings.LastIndex(id, "-")+1:]); err == nil && n%2 == 0 {
		return "hold"
	}
	return "tune"
}

// ---- normalisation helpers ----

var corpusTextReplacer = strings.NewReplacer("’", "'", "‘", "'", "“", "\"", "”", "\"", "–", "-", "—", "-", "\xc2\xa0", " ", "&amp;", "&")

func normText(s string) string {
	s = corpusTextReplacer.Replace(strings.ToLower(s))
	s = strings.Join(strings.Fields(s), " ")
	return strings.Trim(s, " .,;:!*")
}

// corpusTokens splits a text into words and numbers; a number glued to a
// word is two tokens, so the gold's "1TL Zucker" (copied from a page that
// sets the amount and unit in separate elements) pairs with "1 TL Zucker".
func corpusTokens(s string) []string {
	var out []string
	var cur []rune
	flush := func() {
		if len(cur) > 0 {
			out = append(out, string(cur))
			cur = cur[:0]
		}
	}
	for _, r := range strings.ToLower(s) {
		switch {
		case unicode.IsLetter(r):
			if len(cur) > 0 && unicode.IsDigit(cur[len(cur)-1]) {
				flush()
			}
			cur = append(cur, r)
		case unicode.IsDigit(r):
			if len(cur) > 0 && unicode.IsLetter(cur[len(cur)-1]) {
				flush()
			}
			cur = append(cur, r)
		default:
			flush()
		}
	}
	flush()
	return out
}

// tokenF1 is the F1 of the two texts' word multisets (1 when both are empty).
func tokenF1(a, b string) float64 {
	ta, tb := corpusTokens(a), corpusTokens(b)
	if len(ta) == 0 && len(tb) == 0 {
		return 1
	}
	if len(ta) == 0 || len(tb) == 0 {
		return 0
	}
	counts := map[string]int{}
	for _, t := range tb {
		counts[t]++
	}
	common := 0
	for _, t := range ta {
		if counts[t] > 0 {
			counts[t]--
			common++
		}
	}
	if common == 0 {
		return 0
	}
	p := float64(common) / float64(len(ta))
	r := float64(common) / float64(len(tb))
	return 2 * p * r / (p + r)
}

func firstNumber(s string) *float64 {
	var digits strings.Builder
	for _, r := range s {
		if unicode.IsDigit(r) || (digits.Len() > 0 && (r == '.' || r == ',')) {
			if r == ',' {
				r = '.'
			}
			digits.WriteRune(r)
			continue
		}
		if digits.Len() > 0 {
			break
		}
	}
	v, err := strconv.ParseFloat(strings.TrimRight(digits.String(), "."), 64)
	if err != nil {
		return nil
	}
	return &v
}

func floatPtrEqual(a, b *float64) bool {
	if a == nil || b == nil {
		return a == nil && b == nil
	}
	return math.Abs(*a-*b) < 0.01
}

func intPtrEqual(a, b *int) bool {
	if a == nil || b == nil {
		return a == nil && b == nil
	}
	return *a == *b
}

func imageMatches(got string, want []string) bool {
	key := imageKey(got)
	for _, w := range want {
		if imageKey(w) == key {
			return true
		}
	}
	return false
}

// imageKey is a picture's file name without query string or extension, so
// two sizes of one picture from one CDN count as the same picture.
func imageKey(u string) string {
	if i := strings.IndexAny(u, "?#"); i >= 0 {
		u = u[:i]
	}
	u = strings.TrimRight(u, "/")
	if i := strings.LastIndex(u, "/"); i >= 0 {
		u = u[i+1:]
	}
	if i := strings.LastIndex(u, "."); i > 0 {
		u = u[:i]
	}
	return strings.ToLower(u)
}

func absInt(n int) int {
	if n < 0 {
		return -n
	}
	return n
}

func showStr(s *string) string {
	if s == nil {
		return "<nil>"
	}
	return *s
}

func fmtFloatPtr(f *float64) string {
	if f == nil {
		return "-"
	}
	return strconv.FormatFloat(*f, 'f', -1, 64)
}

func fmtIntPtr(i *int) string {
	if i == nil {
		return "-"
	}
	return strconv.Itoa(*i)
}

func readJSONFile(t *testing.T, path string, v any) {
	t.Helper()
	b, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("%s: %v", path, err)
	}
	if err := json.Unmarshal(b, v); err != nil {
		t.Fatalf("%s: %v", path, err)
	}
}

// corpusUnitCode maps a unit as a page writes it, in any of the five
// languages, to the gold's canonical code. It belongs to the scorer, so the
// importer is judged on finding the right unit word whatever it calls it.
func corpusUnitCode(u string) string {
	k := strings.TrimSuffix(strings.ToLower(strings.TrimSpace(u)), ".")
	k = strings.Join(strings.Fields(k), " ")
	if code, ok := corpusUnitCodes[k]; ok {
		return code
	}
	return k
}

var corpusUnitCodes = func() map[string]string {
	groups := map[string]string{
		"g":         "g|gr|gram|grams|gramm|gramos|grammes|gramme|gramo",
		"kg":        "kg|kilogram|kilograms|kilo|kilos|kilogramm",
		"mg":        "mg|milligram|milligrams",
		"oz":        "oz|ounce|ounces|onzas",
		"lb":        "lb|lbs|pound|pounds",
		"ml":        "ml|milliliter|milliliters|millilitre|millilitres|mililitros",
		"cl":        "cl|centilitre|centilitres",
		"dl":        "dl|deciliter",
		"l":         "l|liter|liters|litre|litres|litro|litros",
		"tsp":       "tsp|teaspoon|teaspoons|tl|teel|teelöffel|theelepel|theelepels|c. à café|c.à.c|cc|cuillère à café|cuillères à café|cucharadita|cucharaditas|cdta|cdtas|cdita",
		"tbsp":      "tbsp|tbs|tbl|tablespoon|tablespoons|el|essl|esslöffel|eetlepel|eetlepels|c. à soupe|c.à.s|cs|cuillère à soupe|cuillères à soupe|cucharada|cucharadas|cda|cdas",
		"cup":       "cup|cups|c|tasse|tassen|kopje|kopjes|taza|tazas",
		"fl oz":     "fl oz|fluid ounce|fluid ounces",
		"pint":      "pint|pints",
		"quart":     "quart|quarts|qt",
		"pinch":     "pinch|pinches|prise|prisen|messerspitze|msp|snufje|snufjes|mespunt|mespuntje|pincée|pincées|pizca|pizcas",
		"dash":      "dash|dashes",
		"drop":      "drop|drops|tropfen|druppel|druppels|goutte|gouttes|gota|gotas",
		"splash":    "splash|schuss|scheutje|trait|chorrito|chorro",
		"clove":     "clove|cloves|zehe|zehen|teen|teentje|teentjes|tenen|gousse|gousses|diente|dientes",
		"piece":     "piece|pieces|stück|stk|stücke|stuk|stuks|pièce|pièces|pieza|piezas|unidad|unidades|trozo|trozos",
		"slice":     "slice|slices|scheibe|scheiben|plak|plakken|plakje|plakjes|tranche|tranches|rebanada|rebanadas|loncha|lonchas|rodaja|rodajas",
		"can":       "can|cans|tin|tins|dose|dosen|blik|blikken|blikje|boîte|boîtes|boite|lata|latas",
		"jar":       "jar|jars|glas|gläser|pot|potje|bocal|tarro|frasco",
		"pack":      "pack|packs|package|packages|packet|packets|päckchen|pck|pkg|packung|packungen|zakje|zakjes|pak|pakje|sachet|sachets|paquet|paquete|sobre|sobres",
		"bunch":     "bunch|bunches|bund|bunde|bos|bosje|bosjes|botte|manojo|manojos",
		"sprig":     "sprig|sprigs|zweig|zweige|takje|takjes|brin|brins|ramita|ramitas|rama|ramas",
		"stalk":     "stalk|stalks|stange|stangen|stengel|stengels|tige|branche|branches",
		"head":      "head|heads|kopf|köpfe|krop|kropje|tête",
		"leaf":      "leaf|leaves|blatt|blätter|blad|blaadje|blaadjes|feuille|feuilles|hoja|hojas",
		"handful":   "handful|handfuls|handvoll|handje|handjes|poignée|poignées|puñado|puñados",
		"knob":      "knob|knobs|noix|nuez",
		"stick":     "stick|sticks",
		"sheet":     "sheet|sheets|vel|vellen|velletje|velletjes|lámina|láminas",
		"fillet":    "fillet|fillets|filet|filets|filete|filetes",
		"bottle":    "bottle|bottles|flasche|flaschen|fles|flesje|bouteille|botella",
		"cube":      "cube|cubes|würfel|blokje|blokjes|cubito|cubitos|pastilla|pastillas",
		"bag":       "bag|bags|beutel|zak|sac|bolsa",
		"box":       "box|boxes|schachtel|doos|doosje|caja",
		"container": "container|containers|becher|beker|bekertje|envase|tub",
		"glass":     "glass|glasses|verre|verres|vaso|vasos",
		"cm":        "cm",
		"inch":      "inch|inches|in",
		"ear":       "ear|ears",
		"bulb":      "bulb|bulbs|knolle|knol|bulbe",
		"scoop":     "scoop|scoops",
		"envelope":  "envelope|envelopes",
	}
	m := map[string]string{}
	for code, words := range groups {
		for _, w := range strings.Split(words, "|") {
			m[w] = code
		}
	}
	return m
}()
