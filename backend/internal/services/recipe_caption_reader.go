package services

import (
	"errors"
	"html"
	"regexp"
	"strconv"
	"strings"
	"unicode"
)

// ErrNoRecipeInText answers a text with no ingredient list in it: an
// ordinary video's caption, a post about something else.
var ErrNoRecipeInText = errors.New("no recipe in this text")

// ------------------------------------------------------------------
// Reading a recipe written as free text
//
// A TikTok caption, a YouTube description or a recipe pasted from a
// message. The text is cut into lines (line breaks, bullets, emoji,
// numbered steps and headings all start one), then a small state machine
// gives each line its part of the recipe: a heading opens a part, a
// numbered or written-out sentence after the ingredients opens the method.
// Without an ingredient heading, a run of lines that start with an amount
// is the ingredient list.
// ------------------------------------------------------------------

type captionPart uint8

const (
	partIntro captionPart = iota
	partIngredients
	partMethod
	partOther
)

// captionHeadings are the words that open a part of a written recipe, in
// en, de, fr, es and nl, folded (lower case, no accents).
var captionHeadings = map[captionPart][]string{
	partIngredients: {
		"ingredients", "ingredient list", "zutaten", "ingredientes", "ingredienten", "ingredientenlijst",
		"what you need", "what you'll need", "you'll need", "you will need", "shopping list",
		"einkaufsliste", "benodigdheden", "lo que necesitas", "il vous faut",
	},
	partMethod: {
		"instructions", "methods", "method", "steps", "directions", "how to make it", "how to make", "preparation",
		"zubereitung", "anleitung", "so geht's", "so gehts", "etapes", "deroulement",
		"preparacion", "elaboracion", "instrucciones", "pasos", "modo de preparacion", "procedimiento",
		"bereiding", "bereidingswijze", "werkwijze", "instructies",
	},
	partOther: {
		"notes", "note", "tips", "tip", "tipp", "tipps", "hinweis", "astuce", "astuces", "conservation",
		"nota", "notas", "consejo", "consejos", "nutrition", "nutrition facts", "macros", "nahrwerte",
		"valeurs nutritionnelles", "voedingswaarde", "storage", "aufbewahrung", "bewaren", "equipment",
		"chapters", "timestamps", "per serving", "pro portion", "par portion", "por racion", "per portie",
	},
}

// captionRecipeWords open the ingredients only as a heading of their own
// ("Recipe:", "⬇️ RECEPT ⬇️"): inside a sentence they are just words.
var captionRecipeWords = []string{"recipe", "rezept", "recette", "receta", "recept", "ricetta"}

// captionHeadingOf reads a line that is a heading, and the part it opens.
func captionHeadingOf(line string) (captionPart, bool) {
	f := foldWord(strings.TrimSpace(strings.Trim(line, " *_`:;.-")))
	for _, w := range captionRecipeWords {
		if f == w || f == w+"s" {
			return partIngredients, true
		}
	}
	for _, part := range []captionPart{partIngredients, partMethod, partOther} {
		for _, w := range captionHeadings[part] {
			if !strings.HasPrefix(f, w) {
				continue
			}
			rest := strings.TrimSpace(f[len(w):])
			if r := []rune(rest); len(r) > 0 && unicode.IsLetter(r[0]) {
				continue // "Stepsister", "Notebook"
			}
			// A heading carries at most a short remark: "(serves 4)",
			// "for 4 people", "from Whole Foods Market".
			if len(strings.Fields(rest)) > 6 || opensWithAmount(rest) {
				continue
			}
			return part, true
		}
	}
	return partIntro, false
}

// ---- cutting the text into lines ----

var (
	hashtagRe    = regexp.MustCompile(`#[\p{L}\p{N}_]+`)
	urlRe        = regexp.MustCompile(`https?://\S+`)
	softWideRe   = regexp.MustCompile(`[ \x{00a0}]{2,}(\p{Ll})`)
	wideSpaceRe  = regexp.MustCompile(`[ \x{00a0}]{2,}`)
	keycapRe     = regexp.MustCompile(`(\d)\x{FE0F}?\x{20E3}`)
	inlineBullet = regexp.MustCompile(`(^|\s)(?:[-–—•*▪◦●➤✔✓|]|´´´|\.{3,}|…{2,})+\s*`)
	numberedStep = regexp.MustCompile(`(^|[\s.!?)])(\d{1,2})\s?[.)]\s*(\p{L})`)
	namedStep    = regexp.MustCompile(`(?i)(^|\s)((?:step|schritt|etape|étape|paso|stap)\s*\d{1,2}\s*[:.)-]?)`)
	// stepNumberRe is a step's own number: "1. Heat", "Step 2:", "3) Mix".
	stepNumberRe = regexp.MustCompile(`(?i)^(?:(?:step|schritt|etape|étape|paso|stap)\s*\d{1,2}\s*[:.)-]?|\d{1,2}\s*[.)])\s*`)
	numberedRe   = regexp.MustCompile(`(?i)^(?:(?:step|schritt|etape|étape|paso|stap)\s*\d{1,2}\s*[:.)-]?|\d{1,2}\s*[.)])\s*\p{L}`)
)

// captionHeadingBreak starts a line at a heading inside a flattened
// caption: "… look no further. Ingredients: -2 tbsp oil".
var captionHeadingBreak = func() *regexp.Regexp {
	words := []string{"ingrédients", "ingrediënten", "préparation", "preparación", "elaboración", "étapes", "nährwerte"}
	for _, part := range []captionPart{partIngredients, partMethod, partOther} {
		for _, w := range captionHeadings[part] {
			words = append(words, regexp.QuoteMeta(w))
		}
	}
	return regexp.MustCompile(`(?i)(^|[\s.!?)])((?:` + strings.Join(words, "|") +
		`)(?:\s+(?:for|für|pour|para|voor|from|de|del)\b[^:;\n]{0,30})?\s*(?:\([^)\n]{0,30}\))?\s*[:;])`)
}()

// breakAtHeadings puts each heading of a flattened caption on its own
// line. A heading in lower case counts only where a line could start
// (after a sentence, an emoji or a line break): "blend the following
// ingredients: cream, cheese" is a step.
func breakAtHeadings(re *regexp.Regexp, text string) string {
	var b strings.Builder
	from := 0
	for _, m := range re.FindAllStringSubmatchIndex(text, -1) {
		head := text[m[4]:m[5]]
		if r := []rune(head); unicode.IsLower(r[0]) && !opensLine(text[:m[4]]) {
			continue
		}
		after := text[m[5]:]
		if timeValueRe.MatchString(after) {
			continue // "Préparation : 15 min" is a time, not the method
		}
		if strings.HasPrefix(strings.TrimLeft(after, " "), "http") {
			continue // "Written recipe: https://…" is a link
		}
		b.WriteString(text[from:m[4]])
		b.WriteString("\n" + head + "\n")
		from = m[5]
	}
	b.WriteString(text[from:])
	return b.String()
}

func opensLine(before string) bool {
	if strings.HasSuffix(before, "  ") {
		return true // two spaces: a line break lost in copying
	}
	t := strings.TrimRight(before, " ")
	if t == "" {
		return true
	}
	r := []rune(t)
	last := r[len(r)-1]
	return last == '\n' || last == '.' || last == '!' || last == '?' || last == ':' || isEmojiRune(last)
}

// captionRecipeBreak starts a line at a bare "Recipe:" inside a sentence.
var captionRecipeBreak = regexp.MustCompile(`(?i)(^|[\s.!?])((?:recipe|rezept|recette|receta|recept)\s*[:;])`)

// captionHeadingBeforeAmount: "ingrédients 500g de farine".
var captionHeadingBeforeAmount = regexp.MustCompile(`(?i)(^|[\s.!?])(ingredients|ingrédients|zutaten|ingredientes|ingrediënten|ingredienten)\s+(\d)`)

// captionCapsHeading: "Serves 4 INGREDIENTS ➡️ …", "… to serve METHOD 1. Slice".
var captionCapsHeading = regexp.MustCompile(`(^|\s)(INGREDIENTS|METHOD|INSTRUCTIONS|DIRECTIONS|ZUTATEN|ZUBEREITUNG|ANLEITUNG|INGRÉDIENTS|PRÉPARATION|ÉTAPES|INGREDIENTES|PREPARACIÓN|ELABORACIÓN|INGREDIËNTEN|BEREIDING|BEREIDINGSWIJZE)( *(?:[^\p{L}\s(:;]|\n|$))`)

// captionHeadingBeforeStep: "… for serving Instructions 1.Bring a pot".
var captionHeadingBeforeStep = regexp.MustCompile(`([\s.!?)])(Instructions|Method|Directions|Steps|Preparation|Zubereitung|Anleitung|Préparation|Étapes|Preparación|Elaboración|Pasos|Bereiding|Bereidingswijze|Werkwijze)\s+(1\s?[.)])`)

// zeroWidth: planners end lines with a word joiner and pad blank ones with
// zero width spaces.
var zeroWidth = strings.NewReplacer("\u2060", "\n", "\u200b", "", "\ufeff", "")

// eachRe: "1/2 tsp EACH: paprika, salt" is no heading.
var eachRe = regexp.MustCompile(`(?i)\beach\s*:`)

// numberedAmountRe is an ingredient in a numbered list: "2. 1 tsp salt".
var numberedAmountRe = regexp.MustCompile(`^\d{1,2}\s?[.)]\s+((?:\d|[½¼¾⅓⅔⅛]).*)$`)

type captionLine struct {
	text     string
	bulleted bool
	link     bool
	// numbered: an amount that stood in a numbered list.
	numbered bool
}

// cleanCaption drops what is not text: entities, hashtags, the @ of
// mentions ("2 cdas. @Oléico" keeps the brand).
func cleanCaption(text string) string {
	text = html.UnescapeString(text)
	text = strings.NewReplacer("\r\n", "\n", "\r", "\n", "\u2028", "\n", "\u2029", "\n", "\u0085", "\n", "\t", " ", "@", "").Replace(text)
	text = eachRe.ReplaceAllString(zeroWidth.Replace(text), "each")
	return hashtagRe.ReplaceAllString(text, " ")
}

// captionLines cuts a caption into lines. Two spaces are a line break
// that was lost when the caption was copied onto one line, unless the
// text goes on in lower case.
func captionLines(text string) []captionLine {
	text = cleanCaption(text)
	text = keycapRe.ReplaceAllString(text, "\n$1. ")
	text = captionCapsHeading.ReplaceAllString(text, "$1\n$2\n$3")
	text = captionHeadingBeforeStep.ReplaceAllString(text, "$1\n$2\n$3")
	text = breakAtHeadings(captionHeadingBreak, text)
	text = breakAtHeadings(captionRecipeBreak, text)
	text = softWideRe.ReplaceAllString(text, " $1")
	text = wideSpaceRe.ReplaceAllString(text, "\n")
	text = captionHeadingBeforeAmount.ReplaceAllString(text, "$1\n$2\n$3")
	text = breakAtEmoji(text)
	text = namedStep.ReplaceAllString(text, "$1\n$2 ")
	text = numberedStep.ReplaceAllString(text, "$1\n$2. $3")

	var out []captionLine
	bullet := false // a bullet alone on the line before: "•\n500 g Quark"
	for _, raw := range strings.Split(text, "\n") {
		if urlRe.MatchString(raw) {
			out = append(out, captionLine{text: strings.TrimSpace(raw), link: true})
			continue
		}
		if m := numberedAmountRe.FindStringSubmatch(strings.TrimSpace(raw)); m != nil && len(strings.Fields(beforeDash(m[1]))) <= 8 {
			out = append(out, captionLine{text: remarkInBrackets(m[1]), bulleted: true, numbered: true})
			bullet = false
			continue
		}
		parts := inlineBullet.Split(raw, -1)
		if len(parts) == 2 && opensWithAmount(parts[0]) && startsLower(parts[1]) {
			// "3 cloves of garlic - minced": one dash is a remark, not a list.
			parts = []string{strings.TrimSpace(parts[0]) + ", " + strings.TrimSpace(parts[1])}
		}
		wrote := false
		for _, p := range parts {
			p = strings.TrimSpace(p)
			if hasWordOrNumber(p) {
				out = append(out, captionLine{text: p, bulleted: bullet || len(parts) > 1})
				wrote = true
			}
		}
		if wrote {
			bullet = false
		} else if len(parts) > 1 {
			bullet = true
		}
	}
	return out
}

// beforeDash is a line without the remark after " - ".
func beforeDash(s string) string {
	head, _, _ := strings.Cut(s, " - ")
	return head
}

// remarkInBrackets keeps "600 g thighs - I used 6 thighs" one ingredient.
func remarkInBrackets(s string) string {
	head, remark, ok := strings.Cut(s, " - ")
	if !ok || strings.ContainsAny(remark, "()") {
		return s
	}
	return head + " (" + strings.TrimSpace(remark) + ")"
}

func startsLower(s string) bool {
	for _, r := range strings.TrimSpace(s) {
		return unicode.IsLower(r)
	}
	return false
}

func hasWordOrNumber(s string) bool {
	for _, r := range s {
		if unicode.IsLetter(r) || unicode.IsDigit(r) {
			return true
		}
	}
	return false
}

// breakAtEmoji turns each run of emoji into a line break: captions use
// them as bullets ("✅ 200 g", "🔹150 g") and as line ends ("pollo🍗 200 gr").
func breakAtEmoji(s string) string {
	var b strings.Builder
	inRun := false
	for _, r := range s {
		if isEmojiRune(r) {
			if !inRun {
				b.WriteByte('\n')
				inRun = true
			}
			continue
		}
		inRun = false
		b.WriteRune(r)
	}
	return b.String()
}

func isEmojiRune(r rune) bool {
	switch {
	case r == '°' || r == '®' || r == '©' || r == '™' || r == '℃' || r == '℉':
		return false
	case r == 0xFE0F || r == 0x200D || r == 0x20E3:
		return true
	case r >= 0x1F1E6 && r <= 0x1F1FF, r >= 0x1F3FB && r <= 0x1F3FF:
		return true
	}
	return unicode.Is(unicode.So, r)
}

// ---- what a line says ----

var amountStartRe = regexp.MustCompile(`^(?:\d+(?:[.,/]\d+)?|[½¼¾⅓⅔⅛])`)

func opensWithAmount(s string) bool { return amountStartRe.MatchString(strings.TrimSpace(s)) }

// captionJunkRe matches lines about the post rather than the recipe.
var captionJunkRe = regexp.MustCompile(`(?i)\b(follow|subscribe|abonnier\w*|abonne[zr]?|suscr[ií]bete|volg (me|ons)|link in (my )?bio|lien en bio|enlace en (la |mi )?bio|more recipes|mehr rezepte|plus de recettes|m[aá]s recetas|meer recepten|affiliate|use code|rabattcode|code promo|werbung|anzeige|sponsored|gesponsord|patrocinado|newsletter|my (knives|pans|kitchen gear)|music|musik|musique|m[uú]sica|seo-text|save (this|for later)|enregistre|guarda (esta|este))\b`)

var timestampRe = regexp.MustCompile(`^\(?\d{1,2}:\d{2}(?::\d{2})?\)?\s`)

func isCaptionJunk(line captionLine) bool {
	return line.link || timestampRe.MatchString(line.text) || captionJunkRe.MatchString(line.text)
}

// isSentence: a line of the method, not of the ingredient list.
func isSentence(s string) bool {
	return len(strings.Fields(s)) >= 7 && !opensWithAmount(s)
}

// ---- times and servings ----

const durationPattern = `(\d+(?:[.,]\d+)?)\s*(?:(?:-|–|à|a|bis|to|tot)\s*\d+(?:[.,]\d+)?\s*)?(hours?|hrs?|h|std\.?|stunden?|heures?|horas?|uur|minutes?|minuten|minutos|minuut|mins?)\b`

var (
	durationRe = regexp.MustCompile(`(?i)` + durationPattern)

	timeLabels = []struct {
		re   *regexp.Regexp
		kind string
	}{
		{regexp.MustCompile(`(?i)^(?:total(?:\s+time)?|ready in|gesamtzeit|temps total|tiempo total|totale tijd|totaal|en tout)`), "total"},
		{regexp.MustCompile(`(?i)^(?:prep(?:aration)?(?:\s+time)?|vorbereitung(?:szeit)?|arbeitszeit|zubereitungszeit|temps de pr[ée]paration|pr[ée]paration|tiempo de preparaci[oó]n|preparaci[oó]n|voorbereiding(?:stijd)?|bereidingstijd|bereiding)`), "prep"},
		{regexp.MustCompile(`(?i)^(?:cook(?:ing)?(?:\s+time)?|bak(?:e|ing)\s+time|kochzeit|backzeit|garzeit|koch-?/?backzeit|temps de cuisson|cuisson|tiempo de cocci[oó]n|cocci[oó]n|horneado|kooktijd|baktijd|oventijd)`), "cook"},
	}
	// timeValueRe: the label is followed by its duration, not by a
	// sentence ("Bake for 25 minutes" is a step).
	timeValueRe = regexp.MustCompile(`(?i)^\s*[:：=-]?\s*(?:ca\.?|about|approx\.?|environ|unos|etwa|ongeveer)?\s*` + durationPattern)

	servingsLabelRe = regexp.MustCompile(`(?i)\b(?:serves|servings|serving size|portions?|portionen|yield|makes|quantit[ée]|quantity|raciones|porciones|porties)\s*:?\s*(?:ca\.?|about|approx\.?|environ|unos|ongeveer|etwa)?\s*(\d+)`)
	servingsNounRe  = regexp.MustCompile(`(?i)\b(?:(?:for|für|fur|pour|para|voor)\s+(?:ca\.?\s*|about\s+|environ\s+|unos\s+|ongeveer\s+)?)?(\d+)\s*(?:(?:-|–|à|a|bis|to|tot)\s*\d+\s*)?(people|persons|servings|portions|personen|portionen|personnes|parts|personas|porciones|raciones|porties|stück|stuck|pieces|pièces|piezas|stuks|tronçons)\b`)
	// servingsLineRe: a line that is only a yield ("Serves 4", "Für 4 Personen").
	servingsLineRe = regexp.MustCompile(`(?i)^(?:serves|servings|portions?|portionen|yield|makes|quantit[ée]|quantity|raciones|porciones|porties|for|für|pour|para|voor|\d)`)
)

// minutesIn reads a duration: "1 hr 20 min", "12 à 15 min" (the low end).
func minutesIn(s string) *int {
	total := 0.0
	for i, m := range durationRe.FindAllStringSubmatch(s, 2) {
		v, err := strconv.ParseFloat(strings.ReplaceAll(m[1], ",", "."), 64)
		if err != nil {
			break
		}
		hours := isHourUnit(m[2])
		if i == 1 && hours {
			break // "1 h" then "30 min" adds up; a second duration does not
		}
		if hours {
			v *= 60
		}
		total += v
		if !hours {
			break
		}
	}
	if total <= 0 {
		return nil
	}
	n := int(total + 0.5)
	return &n
}

func isHourUnit(u string) bool {
	u = strings.ToLower(u)
	return strings.HasPrefix(u, "h") || strings.HasPrefix(u, "std") || strings.HasPrefix(u, "stunde") || u == "uur"
}

// readyInRe is a total time told in a sentence: "on the table in 30
// minutes", "fertig in 20 Minuten".
var readyInRe = regexp.MustCompile(`(?i)\b(?:ready in|in|en|fertig in|klaar in|listo en|prêt en)\s+(\d+)\s*(?:minutes|minute|mins|min|minuten|minutos)\b`)

type captionTimes struct{ prep, cook, total *int }

// readTimeLine reads a labelled time: "Prep time: 10 min", "CUISSON : 12
// à 15 min".
func (t *captionTimes) readTimeLine(line string) bool {
	s := strings.TrimSpace(line)
	for _, l := range timeLabels {
		loc := l.re.FindStringIndex(s)
		if loc == nil {
			continue
		}
		rest := s[loc[1]:]
		m := minutesIn(rest)
		if m == nil || !timeValueRe.MatchString(rest) || len(strings.Fields(rest)) > 10 {
			return false
		}
		slot := map[string]**int{"prep": &t.prep, "cook": &t.cook, "total": &t.total}[l.kind]
		if *slot == nil {
			*slot = m
		}
		return true
	}
	return false
}

func servingsIn(s string) string {
	if m := servingsLabelRe.FindString(s); m != "" {
		return strings.TrimSpace(m)
	}
	return strings.TrimSpace(servingsNounRe.FindString(s))
}

// ---- splitting a written-out ingredient list ----

// captionUnitWords are the one-word unit forms, folded and without dots.
var captionUnitWords = func() map[string]bool {
	m := map[string]bool{}
	for _, u := range IngredientUnits {
		for _, f := range u.Forms {
			if !strings.Contains(f, " ") {
				m[strings.Trim(foldWord(f), ".")] = true
			}
		}
	}
	return m
}()

// looseUnitWords are units that stand without a number ("Prise", "Snuf").
var looseUnitWords = func() map[string]bool {
	m := map[string]bool{}
	for _, u := range IngredientUnits {
		for _, f := range u.Forms {
			if u.Loose && !strings.Contains(f, " ") {
				m[strings.Trim(foldWord(f), ".")] = true
			}
		}
	}
	return m
}()

// notIngredientAfterAmount: an amount followed by these is a temperature
// or a duration, so the text around it belongs to the method.
var notIngredientAfterAmount = map[string]bool{
	"grad": true, "degrees": true, "degree": true, "grados": true, "graden": true, "degres": true, "°": true, "°c": true, "°f": true,
	"min": true, "mins": true, "minute": true, "minutes": true, "minuten": true, "minutos": true, "minuut": true,
	"h": true, "hr": true, "hrs": true, "hour": true, "hours": true, "std": true, "stunden": true, "heures": true, "horas": true, "uur": true,
	"side": true, "sides": true,
	"sec": true, "seconds": true, "sekunden": true, "secondes": true, "segundos": true, "seconden": true,
}

// amountJoiners join two numbers into one amount ("2 o 3 dientes") or
// lead into one ("about 2 cups").
var amountJoiners = map[string]bool{
	"to": true, "or": true, "and": true, "x": true, "a": true, "à": true, "ou": true, "o": true, "y": true, "e": true,
	"und": true, "oder": true, "bis": true, "tot": true, "of": true, "en": true, "n": true, "nr": true, "no": true,
	"ca": true, "about": true, "approx": true, "environ": true, "etwa": true, "unos": true, "ongeveer": true, "plus": true,
	"with": true, "mit": true, "avec": true, "con": true, "met": true, "into": true, "on": true, "auf": true,
}

// saltWords start an ingredient of their own after another one:
// "1 tsp chilli powder Salt to taste".
var saltWords = map[string]bool{"salt": true, "salz": true, "sel": true, "sal": true, "zout": true}

// inParens marks the bytes of s inside a pair of brackets.
func inParens(s string) []bool {
	mask := make([]bool, len(s))
	open := -1
	for i := 0; i < len(s); i++ {
		switch {
		case s[i] == '(' && open < 0:
			open = i
		case s[i] == ')' && open >= 0:
			for j := open + 1; j < i; j++ {
				mask[j] = true
			}
			open = -1
		}
	}
	return mask
}

var (
	timesRe    = regexp.MustCompile(`^\d+[x×]$`) // "2x 250g chicken breasts"
	rangeEndRe = regexp.MustCompile(`^[-–]\d+`)  // the 5 of "4-5 cloves"
)

var amountTokRe = regexp.MustCompile(`^(?:\d+(?:[.,/]\d+)?|[½¼¾⅓⅔⅛])`)

// splitAmountRun cuts "400 g Mehl 200 g Grieß 1 TL Salz" before each
// amount that starts a new ingredient.
func splitAmountRun(s string) []string {
	words := strings.Fields(s)
	if len(words) == 0 {
		return nil
	}
	mask := inParens(strings.Join(words, " "))
	at := len(words[0]) + 1
	var out []string
	start := 0
	for i := 1; i < len(words); i++ {
		if !mask[at] && startsNewIngredient(words, i) {
			out = append(out, strings.Join(words[start:i], " "))
			start = i
		}
		at += len(words[i]) + 1
	}
	return append(out, strings.Join(words[start:], " "))
}

// endsAnIngredient: a word after which "Salt" is the next ingredient, not
// the one being measured ("1 Prise Salz").
func endsAnIngredient(word string) bool {
	r := []rune(word)
	last := r[len(r)-1]
	f := strings.Trim(foldWord(word), ".,")
	return (unicode.IsLower(last) || last == ')') && len(r) > 2 &&
		!captionUnitWords[f] && !looseUnitWords[f] && !amountJoiners[f] && !amountTokRe.MatchString(word)
}

func startsNewIngredient(words []string, i int) bool {
	num := amountTokRe.FindString(words[i])
	if num == "" {
		// "1 tl kaneel Snuf zout": a pinch needs no number.
		w := []rune(words[i])
		p := []rune(words[i-1])
		last := p[len(p)-1]
		f := strings.Trim(foldWord(words[i]), ".,")
		return unicode.IsUpper(w[0]) && (looseUnitWords[f] && unicode.IsLower(last) || saltWords[f] && endsAnIngredient(words[i-1]))
	}
	prev := words[i-1]
	pr := []rune(prev)
	last := pr[len(pr)-1]
	if !(unicode.IsLetter(last) || last == ')' || last == '®' || last == '.' || last == ',') {
		return false
	}
	prevWord := strings.Trim(foldWord(prev), ".,")
	if amountJoiners[prevWord] || timesRe.MatchString(prevWord) {
		return false
	}
	next := strings.Trim(foldWord(rangeEndRe.ReplaceAllString(words[i][len(num):], "")), ".,")
	if next == "" && i+1 < len(words) {
		next = strings.Trim(foldWord(words[i+1]), ".,")
	}
	if notIngredientAfterAmount[next] || strings.HasPrefix(next, "°") {
		return false
	}
	return captionUnitWords[next] || len([]rune(next)) >= 3 || strings.HasPrefix(next, "(")
}

// sentenceBreakRe: ". " or "! " between two ingredients on one line.
var sentenceBreakRe = regexp.MustCompile(`([\p{L})®])[.!]\s+`)

// splitIngredientLine turns one line of an ingredient list into the
// ingredients it holds.
func splitIngredientLine(s string) []string {
	var pieces []string
	from := 0
	mask := inParens(s)
	for _, m := range sentenceBreakRe.FindAllStringSubmatchIndex(s, -1) {
		end := m[3] // just after the letter before the stop
		if end < len(mask) && mask[end] {
			continue
		}
		word := strings.Trim(foldWord(s[strings.LastIndex(s[:end], " ")+1:end]), ".,()")
		if captionUnitWords[word] || len([]rune(word)) <= 2 {
			continue // an abbreviation: "cdas.", "ca.", "z. B."
		}
		pieces = append(pieces, s[from:end])
		from = m[1]
	}
	pieces = append(pieces, s[from:])

	var out []string
	for _, p := range pieces {
		for _, q := range splitCommaList(p) {
			out = append(out, splitAmountRun(q)...)
		}
	}
	return out
}

// splitCommaList splits "500 g Mehl, 350 ml Wasser, 1 EL Salz" and a list
// written as a sentence ("des saucisses, du fromage, des œufs, …"), but
// not "1 onion, finely chopped".
func splitCommaList(s string) []string {
	parts := splitOnListCommas(s)
	if len(parts) < 2 {
		return []string{s}
	}
	amounts := 0
	for _, p := range parts {
		if opensWithAmount(p) {
			amounts++
		}
	}
	switch {
	case amounts >= 2 && opensWithAmount(parts[0]):
		var out []string
		for _, p := range parts {
			p = strings.TrimSpace(p)
			switch {
			case p == "":
			case !opensWithAmount(p) && len(out) > 0:
				out[len(out)-1] += ", " + p // a remark on the one before
			default:
				out = append(out, p)
			}
		}
		return out
	case amounts == 0 && len(parts) >= 4:
		return parts
	}
	return []string{s}
}

// splitOnListCommas cuts at commas, but not at a decimal comma ("1,5 l").
func splitOnListCommas(s string) []string {
	var parts []string
	from := 0
	mask := inParens(s)
	for i := 0; i < len(s); i++ {
		if s[i] != ',' || mask[i] {
			continue
		}
		if i > 0 && i+1 < len(s) && isASCIIDigit(s[i-1]) && isASCIIDigit(s[i+1]) {
			continue
		}
		parts = append(parts, s[from:i])
		from = i + 1
	}
	return append(parts, s[from:])
}

func isASCIIDigit(b byte) bool { return b >= '0' && b <= '9' }

const ingredientTrim = " \t.,;:!-–—*·"

// ---- the reader ----

type runLine struct{ section, text string }

type captionReader struct {
	part        captionPart
	section     string
	intro       []string
	ingredients []RecipeClipIngredient
	steps       []string
	times       captionTimes
	servings    string
	// run holds the latest lines that start with an amount, read before any
	// ingredient heading: a list written without one.
	run []runLine
	// runLabel is the group the run is in: "For the curry" over its amounts.
	runLabel string
	// named is the short phrase just before the ingredient heading, which
	// usually names the dish: "One Pot Sausage Pasta 🍝 Ingredients:".
	named string
	// label is a group heading seen among the steps ("For the gravy:"),
	// which names the ingredients when their heading comes next.
	label string
}

// ParseRecipeText reads a recipe written as free text: a caption, a video
// description or a pasted recipe. A text with no ingredient list in it is
// not a recipe and answers ErrNoRecipeInText.
func ParseRecipeText(text string) (*RecipeClipResponse, error) {
	r := &captionReader{}
	for _, line := range captionLines(text) {
		r.read(line)
	}
	r.closeRun()
	if len(r.ingredients) < 2 {
		return nil, ErrNoRecipeInText
	}
	title := r.title(text)
	intro := r.intro
	// The line that named the dish is its title, not also its description.
	if len(intro) > 0 && foldWord(strings.TrimSpace(intro[0])) == foldWord(title) {
		intro = intro[1:]
	}
	clip := &RecipeClipResponse{
		Title:           title,
		Description:     strings.Join(intro, "\n"),
		InstructionsMD:  strings.Join(r.steps, "\n"),
		Ingredients:     r.ingredients,
		PrepTimeMinutes: r.times.prep,
		CookTimeMinutes: r.times.cook,
		TotalMinutes:    r.times.total,
		Nutrition:       captionNutrition(text),
	}
	if r.servings != "" {
		s := r.servings
		clip.Servings = &s
	}
	if len(clip.Description) > 500 {
		clip.Description = clip.Description[:strings.LastIndex(clip.Description[:500], " ")]
	}
	return clip, nil
}

func (r *captionReader) read(line captionLine) {
	if loc := captionJunkRe.FindStringIndex(line.text); loc != nil && !line.link && loc[0] > 0 {
		// "Finish with parsley. More recipes on my site": the sentences
		// before the promo are the recipe's.
		if end := strings.LastIndexAny(line.text[:loc[0]], ".!?"); end > 0 {
			r.read(captionLine{text: line.text[:end+1], bulleted: line.bulleted})
			line.text = line.text[end+1:]
		}
	}
	if isCaptionJunk(line) {
		if r.part == partMethod && len(r.steps) > 0 {
			r.part = partOther
		}
		return
	}
	s := line.text
	if r.times.readTimeLine(s) {
		return
	}
	if v := servingsIn(s); v != "" && servingsLineRe.MatchString(s) && len(strings.Fields(s)) <= 8 && r.part != partMethod {
		if r.servings == "" {
			r.servings = v
		}
		if _, heading := captionHeadingOf(s); !heading {
			return
		}
	}
	if part, ok := captionHeadingOf(s); ok {
		if part == partIngredients && r.servings == "" {
			r.servings = servingsIn(s)
		}
		r.closeRun()
		if part == partIngredients && r.named == "" && len(r.intro) > 0 {
			r.named = r.intro[len(r.intro)-1]
		}
		r.part = part
		r.section = ""
		if part == partIngredients {
			r.section = r.label
		}
		r.label = ""
		return
	}
	switch r.part {
	case partIntro:
		r.readIntro(line)
	case partIngredients:
		r.readIngredient(line)
	case partMethod:
		if line.numbered && r.stepsWereIngredients() {
			r.readIngredient(line)
			return
		}
		r.label = ""
		r.readStep(s)
	case partOther:
		// A tip between numbered steps: the next step goes on.
		if numberedRe.MatchString(s) && len(r.steps) > 0 {
			r.part = partMethod
			r.readStep(s)
		}
	}
}

// stepsWereIngredients: in a numbered ingredient list a line without an
// amount ("6. Oil") looked like the first step; the next amount shows it
// was not.
func (r *captionReader) stepsWereIngredients() bool {
	if len(r.ingredients) == 0 || len(r.steps) > 2 {
		return false
	}
	for _, s := range r.steps {
		if len(strings.Fields(s)) > 6 {
			return false
		}
	}
	steps := r.steps
	r.steps = nil
	r.part = partIngredients
	for _, s := range steps {
		if label, _, ok := sectionLabel(s); ok {
			r.section = label
			continue
		}
		r.addIngredient(s)
	}
	return true
}

func (r *captionReader) readIntro(line captionLine) {
	s := line.text
	if opensWithAmount(s) && !numberedRe.MatchString(s) {
		if pieces := splitIngredientLine(s); !isSentence(pieces[0]) {
			for _, p := range pieces {
				r.run = append(r.run, runLine{r.runLabel, p})
			}
			return
		}
	}
	if label, rest, ok := sectionLabel(s); ok && rest == "" && sectionLeadRe.MatchString(s) {
		r.runLabel = label
		return
	}
	if len(r.run) > 0 {
		r.closeRun()
		if r.part == partIngredients {
			r.readIngredient(line)
			return
		}
	}
	if r.servings == "" {
		r.servings = servingsIn(s)
	}
	if m := readyInRe.FindStringSubmatch(s); m != nil && r.times.total == nil {
		if n, err := strconv.Atoi(m[1]); err == nil {
			r.times.total = &n
		}
	}
	r.intro = append(r.intro, s)
}

// closeRun keeps a run of amount lines read before any heading as the
// ingredient list when it is long enough to be one.
func (r *captionReader) closeRun() {
	run, label := r.run, r.runLabel
	r.run, r.runLabel = nil, ""
	if len(run) == 0 {
		return
	}
	if len(run) < 3 || len(r.ingredients) > 0 {
		for _, l := range run {
			r.intro = append(r.intro, l.text)
		}
		return
	}
	for _, l := range run {
		r.section = l.section
		r.addIngredient(l.text)
	}
	r.section = label
	r.part = partIngredients
}

// midLabelRe: "For the rice:" or one capitalised word and a colon inside a
// line of amounts.
var midLabelRe = regexp.MustCompile(`^(.*?\S)\s+((?:For|Für|Pour|Para|Voor)(?:\s+\p{L}+){1,3}|\p{Lu}[\p{L}-]+):\s*(\S.*)$`)

var sectionLeadRe = regexp.MustCompile(`(?i)^(?:for|für|fur|pour|para|voor)\s`)

func (r *captionReader) readIngredient(line captionLine) {
	s := line.text
	if numberedRe.MatchString(s) {
		r.part = partMethod
		r.readStep(s)
		return
	}
	// A group heading inside a flattened line: "… Wasser Öl-Buttermischung: 70 g Butter".
	if m := midLabelRe.FindStringSubmatch(s); m != nil && opensWithAmount(s) {
		r.readIngredient(captionLine{text: m[1], bulleted: line.bulleted})
		r.section = m[2]
		r.readIngredient(captionLine{text: m[3], bulleted: line.bulleted})
		return
	}
	// A group heading: "For the sauce:", "Öl-Buttermischung:", "Para la salsa".
	if label, rest, ok := sectionLabel(s); ok {
		r.section = label
		if rest == "" {
			return
		}
		s = rest
	}
	pieces := splitIngredientLine(s)
	listed := len(splitOnListCommas(s)) >= 4 // "des saucisses, du fromage, …"
	for i, p := range pieces {
		if !line.bulleted && !listed && isSentence(p) && len(r.ingredients) > 0 {
			// The method starts: "Sal, pimienta y aceite. El horno ya caliente a 240…"
			r.part = partMethod
			if at := strings.Index(s, p); at >= 0 {
				r.readStep(s[at:])
			} else {
				r.readStep(strings.Join(pieces[i:], " "))
			}
			return
		}
		if strings.HasSuffix(strings.TrimSpace(p), "!") && !opensWithAmount(p) {
			continue // "Thats it!"
		}
		r.addIngredient(p)
	}
}

func sectionLabel(s string) (label, rest string, ok bool) {
	t := strings.TrimSpace(s)
	if i := strings.Index(t, ":"); i > 0 {
		head := strings.TrimSpace(t[:i])
		if !strings.ContainsAny(head, "0123456789.!?") && len(strings.Fields(head)) <= 4 {
			return head, strings.TrimSpace(t[i+1:]), true
		}
	}
	if sectionLeadRe.MatchString(t) && !strings.ContainsAny(t, "0123456789") && len(strings.Fields(t)) <= 5 {
		return strings.TrimRight(t, " :"), "", true
	}
	return "", "", false
}

func (r *captionReader) addIngredient(p string) {
	p = strings.Trim(strings.TrimSpace(p), ingredientTrim)
	if !hasWordOrNumber(p) {
		return
	}
	ing := ParseIngredient(p)
	if ing.Name == "" && ing.Quantity == 0 {
		return
	}
	if n := len(r.ingredients); n > 0 && isBareAmount(p) {
		// The name came first: "Boneless chicken 1kg".
		if last := r.ingredients[n-1]; last.Quantity == 0 && last.Section == r.section {
			named := ParseIngredient(p + " " + last.RawText)
			named.RawText = last.RawText + " " + p
			named.Section = r.section
			r.ingredients[n-1] = named
			return
		}
	}
	ing.Section = r.section
	r.ingredients = append(r.ingredients, ing)
}

// bareCountWords say how big or how many, never what.
var bareCountWords = map[string]bool{
	"nos": true, "no": true, "pcs": true, "pc": true, "pieces": true, "piece": true, "medium": true, "large": true,
	"small": true, "size": true, "sized": true, "big": true, "whole": true, "to": true, "or": true,
}

var bracketsRe = regexp.MustCompile(`\([^)]*\)`)

// isBareAmount: an amount that names nothing ("2 tbsp", "3-4 medium size").
func isBareAmount(s string) bool {
	if !opensWithAmount(s) {
		return false
	}
	for _, w := range strings.Fields(bracketsRe.ReplaceAllString(s, " ")) {
		w = strings.TrimLeft(strings.Trim(foldWord(w), ".,"), "0123456789.,/-–½¼¾⅓⅔⅛")
		if w != "" && w != "rd" && w != "th" && !captionUnitWords[w] && !bareCountWords[w] {
			return false
		}
	}
	return true
}

func (r *captionReader) readStep(s string) {
	s = strings.TrimSpace(stepNumberRe.ReplaceAllString(s, ""))
	if !hasWordOrNumber(s) {
		return
	}
	if label, rest, ok := sectionLabel(s); ok && rest == "" {
		r.label = label
		return // "Für den Teig:" over a group of steps
	}
	if strings.HasSuffix(s, "?") {
		return // "Do you make it with onion?": a question to the viewer
	}
	r.steps = append(r.steps, s)
}

// title names the dish: the caption's opening words when they are short
// ("Msemen 😍🇲🇦 Rezept ⬇️"), else the short phrase just before the
// ingredients ("… so easy! One Pot Sausage Pasta 🍝 Ingredients:").
func (r *captionReader) title(text string) string {
	opening := undecoratedTitle(captionOpening(text))
	named := undecoratedTitle(lastPhrase(r.named))
	if startsLower(named) && opening != "" {
		named = "" // the end of a sentence: "… lightly spicy, and comforting"
	}
	if n := len(strings.Fields(named)); n > 0 && n <= 5 && !strings.Contains(named, "?") {
		return named
	}
	if n := len(strings.Fields(opening)); n > 0 && n <= 6 && !strings.Contains(opening, "?") {
		return opening
	}
	if n := len(strings.Fields(named)); n > 0 && n <= 7 {
		return named
	}
	return opening
}

// titleDecorationRe is the word "recipe" around a dish's name: "CHILI
// RECIPE", "Mijn recept voor BANANENBROOD", "Koh Rezept".
var titleDecorationRe = regexp.MustCompile(`(?i)^(?:(?:my|mijn|mein|meine|ma|mon|mi)\s+)?(?:recipe|recept|rezept|recette|receta)\s+(?:for|voor|für|de|du|para|van)\s+|\s+(?:recipe|recept|rezept|recette|receta)$`)

func undecoratedTitle(t string) string {
	return strings.TrimSpace(titleDecorationRe.ReplaceAllString(t, ""))
}

func lastPhrase(s string) string {
	s = strings.TrimRight(s, " .!:;")
	if i := strings.LastIndexAny(s, ".!?,"); i >= 0 {
		s = s[i+1:]
	}
	return strings.Trim(s, " -–—|:;*")
}

// captionOpening is the caption's first words up to a sentence end, an
// emoji or a heading; "" when it opens with its ingredients.
func captionOpening(text string) string {
	text = breakAtEmoji(wideSpaceRe.ReplaceAllString(cleanCaption(text), "\n"))
	for _, line := range strings.Split(text, "\n") {
		t := strings.TrimSpace(line)
		if !hasWordOrNumber(t) || urlRe.MatchString(t) || captionJunkRe.MatchString(t) {
			continue
		}
		if _, heading := captionHeadingOf(t); heading || opensWithAmount(t) {
			return ""
		}
		if loc := captionHeadingBreak.FindStringIndex(t); loc != nil {
			t = t[:loc[0]]
		}
		if i := strings.IndexAny(t, ".!?:…"); i > 0 {
			t = t[:i]
		}
		t = strings.Trim(t, " -–—|,;*")
		if len(t) > 80 {
			t = t[:strings.LastIndex(t[:80], " ")]
		}
		return t
	}
	return ""
}
