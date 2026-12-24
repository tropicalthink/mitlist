package services

import (
	"regexp"
	"slices"
	"strconv"
	"strings"
	"unicode/utf8"

	"golang.org/x/net/html"
)

// Pages that hold a recipe without the usual markup: the whole list in one
// string, lines parted by <br>, labels that are plain or bold words, steps
// under numbered headings, a list of amounts under no heading at all. Every
// reader here runs only after the stricter ones (recipe_parser_groups.go)
// found nothing.

var (
	// ingredientsWordRe and methodWordRe find the words anywhere in a
	// heading ("Diese Zutaten brauchst du", "Rezept-Anleitung für …").
	ingredientsWordRe = regexp.MustCompile(`(?i)(^|[^\pL])(ingredients|zutaten|ingrédients|ingredientes|ingrediënten|ingredienten|benodigdheden)([^\pL]|$)`)
	methodWordRe      = regexp.MustCompile(`(?i)(^|[^\pL])(instructions|directions|method|zubereitung|anleitung|préparation|preparación|elaboración|bereiding|bereidingswijze|werkwijze)([^\pL]|$)`)
	// methodLabelRe is a method heading that is that word alone.
	methodLabelRe = regexp.MustCompile(`(?i)^(instructions|directions|method|zubereitung|anleitung|préparation|preparación|elaboración|bereiding|bereidingswijze|werkwijze)$`)
	// numberedHeadingRe is a step written as a heading ("1. Fríe las patatas:").
	numberedHeadingRe = regexp.MustCompile(`^\d{1,2}\s*[.):]\s*(\pL.*)$`)
	ordinalRe         = regexp.MustCompile(`^\d+\.\s`)
	// yieldLineRe is a line that says how much the recipe makes, listed
	// among its ingredients or steps.
	yieldLineRe = regexp.MustCompile(`(?i)^(ergibt|reicht für|serves|makes|yields?|donne|rinde|salen|voor|für|pour|para|for)\s+(ca\.?\s*|about\s+|environ\s+|unos\s+|ongeveer\s+)?\d+([\s–-]+\d+)?\s*[\pL\d-]*(\s+\pL+)?\.?$`)
	// inlineLeadRe opens a list written as one sentence ("Ingredientes para
	// 4 personas: 4 patatas, …").
	inlineLeadRe = regexp.MustCompile(`(?i)^(ingredients?|zutaten|ingrédients?|ingredientes?|ingrediënten|ingredienten|benodigdheden)([^\pL:][^:]{0,60})?:\s*`)
	lastAndRe    = regexp.MustCompile(`(?i)^(.*\S)\s+(?:and|und|et|y|e|en)\s+(\S.*)$`)
)

// wholeListLines parts ingredients a site put into one string: by its line
// breaks, else, for a sentence that opens with the word "ingredients", by
// its commas. Any other list is left as it is.
func wholeListLines(in []string) []string {
	if len(in) != 1 {
		return in
	}
	var out []string
	for _, l := range strings.Split(in[0], "\n") {
		if l = strings.TrimSpace(l); l != "" && !yieldLineRe.MatchString(l) {
			out = append(out, l)
		}
	}
	if len(out) != 1 {
		return out
	}
	lead := inlineLeadRe.FindString(out[0])
	if lead == "" {
		return out
	}
	parts := splitListSentence(strings.TrimRight(out[0][len(lead):], ". "))
	if len(parts) < 3 {
		return out
	}
	return parts
}

// splitListSentence parts "4 patatas, 1 cebolla (grande, dulce) y sal" at the
// commas outside brackets and numbers, and at the last "and".
func splitListSentence(s string) []string {
	var parts []string
	depth, start := 0, 0
	for i := 0; i < len(s); i++ {
		switch s[i] {
		case '(', '[':
			depth++
		case ')', ']':
			depth--
		case ',', ';':
			inNumber := s[i] == ',' && i > 0 && i+1 < len(s) && isASCIIDigit(s[i-1]) && isASCIIDigit(s[i+1])
			if depth <= 0 && !inNumber {
				parts = append(parts, s[start:i])
				start = i + 1
			}
		}
	}
	last := strings.TrimSpace(s[start:])
	if m := lastAndRe.FindStringSubmatch(last); m != nil && len(parts) > 0 {
		parts = append(parts, m[1], m[2])
	} else {
		parts = append(parts, last)
	}
	out := parts[:0]
	for _, p := range parts {
		if p = strings.TrimSpace(p); p != "" {
			out = append(out, p)
		}
	}
	return out
}

// brokenLine is one line of a paragraph parted by <br>.
type brokenLine struct {
	text string
	bold bool
}

// brokenLines reads paragraph n line by line; one line when it has no <br>.
func brokenLines(n *html.Node) []brokenLine {
	var out []brokenLine
	var b strings.Builder
	bold, plain := false, false
	flush := func() {
		if t := strings.Join(strings.Fields(b.String()), " "); t != "" {
			out = append(out, brokenLine{text: t, bold: bold && !plain})
		}
		b.Reset()
		bold, plain = false, false
	}
	var rec func(c *html.Node, inBold bool)
	rec = func(c *html.Node, inBold bool) {
		if c.Type == html.TextNode {
			b.WriteString(c.Data)
			b.WriteByte(' ')
			if strings.TrimSpace(c.Data) != "" {
				bold, plain = bold || inBold, plain || !inBold
			}
			return
		}
		if c.Type == html.ElementNode {
			if pageSkipTags[c.Data] {
				return
			}
			if c.Data == "br" {
				flush()
				return
			}
			inBold = inBold || c.Data == "strong" || c.Data == "b"
		}
		for k := c.FirstChild; k != nil; k = k.NextSibling {
			rec(k, inBold)
		}
	}
	rec(n, false)
	flush()
	return out
}

// paragraphBlocks reads a paragraph that is more than prose: a lone label
// ("Zutaten") is a heading, and lines parted by <br> are a list when they
// are amounts, under a heading when the first is a bold label. nil when it
// is an ordinary paragraph.
func paragraphBlocks(n *html.Node) []outlineBlock {
	lines := brokenLines(n)
	if len(lines) == 0 {
		return nil
	}
	label := strings.TrimSpace(strings.TrimRight(lines[0].text, ":： "))
	isLabel := genericIngredientsHeadingRe.MatchString(label) || methodLabelRe.MatchString(label)
	if len(lines) == 1 {
		if isLabel {
			return []outlineBlock{{Kind: outlineHeading, Level: boldHeadingLevel, Text: lines[0].text}}
		}
		return nil
	}
	var out []outlineBlock
	rest := lines
	if isLabel || lines[0].bold && !startsWithAmount(lines[0].text) && utf8.RuneCountInString(lines[0].text) <= maxGroupHeadingRunes {
		out = append(out, outlineBlock{Kind: outlineHeading, Level: boldHeadingLevel, Text: lines[0].text})
		rest = lines[1:]
	}
	items := make([]string, len(rest))
	for i, l := range rest {
		items[i] = l.text
	}
	if len(items) >= 3 && amountLines(items)*2 >= len(items) {
		return append(out, outlineBlock{Kind: outlineList, Items: items})
	}
	if out == nil {
		return nil
	}
	return append(out, outlineBlock{Kind: outlineParagraph, Text: strings.Join(items, " ")})
}

// amountLines counts the lines that open with an amount; "2. Bundesliga" is
// an ordinal.
func amountLines(items []string) int {
	n := 0
	for _, it := range items {
		if startsWithAmount(it) && !ordinalRe.MatchString(it) {
			n++
		}
	}
	return n
}

// measuredList tells an ingredient list from any other list with numbers in
// it: half its lines open with an amount, and one in three names a unit.
// Headlines, tables and menus have the numbers but no "250 g".
func measuredList(b outlineBlock) bool {
	if b.Kind != outlineList || len(b.Items) < 2 || b.Links*2 >= len(b.Items) {
		return false
	}
	if amountLines(b.Items)*2 < len(b.Items) {
		return false
	}
	units := 0
	for _, it := range b.Items {
		if ing := ParseIngredient(it); ing.Quantity > 0 && ing.UnitCode != "" {
			units++
		}
	}
	return units*3 >= len(b.Items)
}

// looseIngredients finds the ingredients under no heading that leads with the
// word: the lists below a heading that holds it somewhere, else the page's
// first measured list with the measured lists around it (an article's basic
// recipe comes before its variations). after is the index of the
// block behind them; 0 when there are none.
func looseIngredients(outline []outlineBlock) (lines []string, after int) {
	for i, anchor := range outline {
		if !headingTitled(anchor, ingredientsWordRe, 10) {
			continue
		}
		lines, after = nil, 0
		for j, b := range outline[i+1:] {
			if b.Kind == outlineHeading && (endsSection(b, anchor.Level) || headingTitled(b, methodWordRe, 12)) {
				break
			}
			if measuredList(b) {
				lines = append(lines, b.Items...)
				after = i + 1 + j + 1
			}
		}
		if len(lines) >= 3 {
			return lines, after
		}
	}
	best := slices.IndexFunc(outline, func(b outlineBlock) bool { return measuredList(b) && len(b.Items) >= 3 })
	if best < 0 {
		return tinyList(outline)
	}
	// A recipe's groups sit together: at most a heading and a line of prose
	// between two of its lists.
	const between = 2
	first, last := best, best
	for i, gap := best-1, 0; i >= 0 && gap <= between; i-- {
		if gap++; measuredList(outline[i]) {
			first, gap = i, 0
		}
	}
	for i, gap := best+1, 0; i < len(outline) && gap <= between; i++ {
		if gap++; measuredList(outline[i]) {
			last, gap = i, 0
		}
	}
	lines = nil
	for _, b := range outline[first : last+1] {
		if measuredList(b) {
			lines = append(lines, b.Items...)
		}
	}
	return lines, last + 1
}

// tinyList reads a recipe too short to tell by its units ("2 carrots",
// "1 onion"): only amounts, and a list of steps right behind it.
func tinyList(outline []outlineBlock) (lines []string, after int) {
	for i := 0; i+1 < len(outline); i++ {
		b, next := outline[i], outline[i+1]
		if b.Kind == outlineList && len(b.Items) >= 2 && b.Links == 0 && amountLines(b.Items) == len(b.Items) &&
			next.Kind == outlineList && next.Links == 0 && amountLines(next.Items) == 0 {
			return b.Items, i + 1
		}
	}
	return nil, 0
}

// looseMethod finds steps under no heading that leads with the word: under
// numbered headings, under a heading that holds the word somewhere, else
// what follows the ingredients (after, from looseIngredients or 0).
func looseMethod(outline []outlineBlock, after int) []string {
	if steps := numberedHeadingSteps(outline); len(steps) > 0 {
		return steps
	}
	for i, anchor := range outline {
		if !headingTitled(anchor, methodWordRe, 12) {
			continue
		}
		steps, ok := stepsUnder(outline[i+1:], func(b outlineBlock) bool { return endsSection(b, anchor.Level) })
		if ok && len(steps) > 0 {
			return proseSteps(steps)
		}
	}
	if after == 0 {
		after = afterIngredients(outline)
	}
	if after == 0 || after >= len(outline) {
		return nil
	}
	rest := outline[after:]
	// Prose right under the list, up to the next heading.
	if steps, _ := stepsUnder(rest, func(outlineBlock) bool { return true }); len(proseSteps(steps)) > 0 {
		return proseSteps(steps)
	}
	// Else the parts that follow, while they rank with the first that has any.
	for i, b := range rest {
		if b.Kind != outlineHeading {
			continue
		}
		if headingTitled(b, notesHeadingRe, 6) {
			return nil
		}
		part, _ := stepsUnder(rest[i+1:], func(outlineBlock) bool { return true })
		if len(proseSteps(part)) == 0 {
			continue
		}
		steps, _ := stepsUnder(rest[i+1:], func(h outlineBlock) bool { return h.Level < b.Level })
		return proseSteps(steps)
	}
	return nil
}

// afterIngredients is the index behind the list under the page's
// ingredients heading; 0 when it has none.
func afterIngredients(outline []outlineBlock) int {
	for i, anchor := range outline {
		if !headingTitled(anchor, ingredientsHeadingRe, 8) {
			continue
		}
		last := 0
		for j, b := range outline[i+1:] {
			if b.Kind == outlineHeading && endsSection(b, anchor.Level) {
				break
			}
			if b.Kind == outlineList {
				last = i + 1 + j + 1
			}
		}
		if last > 0 {
			return last
		}
	}
	return 0
}

// numberedHeadingSteps reads steps written as headings, "1. Fríe las
// patatas:" and the prose below each. The last one has no heading behind it,
// so it takes no more paragraphs than the longest before it.
func numberedHeadingSteps(outline []outlineBlock) []string {
	var steps []string
	longest := 0
	for i := 0; i < len(outline); i++ {
		m := numberedHeadingRe.FindStringSubmatch(strings.TrimSpace(outline[i].Text))
		if outline[i].Kind != outlineHeading || m == nil {
			continue
		}
		if !strings.HasPrefix(strings.TrimSpace(outline[i].Text), strconv.Itoa(len(steps)+1)) {
			continue
		}
		var prose []string
		more := false
		for _, b := range outline[i+1:] {
			if b.Kind == outlineHeading {
				more = numberedHeadingRe.MatchString(strings.TrimSpace(b.Text))
				break
			}
			if b.Kind == outlineParagraph {
				prose = append(prose, b.Text)
			}
		}
		if more {
			longest = max(longest, len(prose))
		} else if len(prose) > max(longest, 1) {
			prose = prose[:max(longest, 1)]
		}
		if len(prose) == 0 {
			// Headings alone are a ranking ("1. Best stand mixer"), not steps.
			return nil
		}
		title := strings.TrimRight(strings.TrimSpace(m[1]), ":：. ")
		steps = append(steps, title+": "+strings.Join(prose, " "))
	}
	if len(steps) < 2 {
		return nil
	}
	return steps
}

// proseSteps keeps the lines long enough to be a step, without their own
// numbers, and drops the yield and lines that only announce something.
func proseSteps(steps []string) []string {
	var out []string
	for _, s := range steps {
		s = stepNumberRe.ReplaceAllString(strings.TrimSpace(s), "")
		if utf8.RuneCountInString(s) < 25 || yieldLineRe.MatchString(s) || strings.HasSuffix(s, ":") {
			continue
		}
		out = append(out, s)
	}
	return out
}

// withoutStepLines drops an ingredient that is one of the recipe's steps:
// sites that build their data from every list on the page put both in it.
func withoutStepLines(ings []RecipeClipIngredient, md string) []RecipeClipIngredient {
	steps := " " + strings.Join(lineTokens(md), " ") + " "
	out := ings[:0:0]
	for _, ing := range ings {
		if words := lineTokens(ing.RawText); ing.Quantity == 0 && len(words) >= 6 && strings.Contains(steps, " "+strings.Join(words, " ")+" ") {
			continue
		}
		out = append(out, ing)
	}
	if len(out) == 0 {
		return ings
	}
	return out
}
