package services

import (
	"regexp"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/PuerkitoBio/goquery"
	"golang.org/x/net/html"
)

// ingredientGroup is a run of a page's ingredient lines under one heading
// ("For the sauce", "Für den Teig"). Section is "" for lines under no
// heading of their own, such as the lines right under "Ingredients".
type ingredientGroup struct {
	Section string
	Lines   []string
}

var (
	// ingredientsHeadingRe is the heading over a recipe's ingredients in
	// the five corpus languages, alone or followed by a few words
	// ("Zutaten für 4 Portionen").
	ingredientsHeadingRe = regexp.MustCompile(`(?i)^(ingredients?|zutaten|ingrédients?|ingredientes?|ingrediënten|ingredienten|benodigdheden)\b`)
	// notesHeadingRe is a heading after a method that is not part of it.
	notesHeadingRe = regexp.MustCompile(`(?i)^(notes?|notas?|tips?|notizen|hinweise?|tipps?|astuces?|conseils?|consejos?|trucos?|opmerkingen|nutrition|nährwerte)\b`)
	// methodHeadingRe is the heading over a recipe's method.
	methodHeadingRe = regexp.MustCompile(`(?i)^(instructions?|directions?|method|preparation|steps|zubereitung|anleitung|so geht's|préparation|preparación|elaboración|cómo hacer|como hacer|cómo preparar|como preparar|bereiding|bereidingswijze|werkwijze|how to make)\b`)
	// genericIngredientsHeadingRe is that heading alone: it names no group.
	genericIngredientsHeadingRe = regexp.MustCompile(`(?i)^(ingredients?|zutaten|ingrédients?|ingredientes?|ingrediënten|ingredienten|benodigdheden)$`)
)

// Elements whose text a reader never sees as recipe content.
var pageSkipTags = map[string]bool{
	"script": true, "style": true, "noscript": true, "template": true, "svg": true,
	"button": true, "select": true, "option": true, "input": true, "textarea": true,
	"iframe": true, "nav": true,
}

// Elements that make a block; a group heading holds none of them.
var pageBlockTags = map[string]bool{
	"ul": true, "ol": true, "li": true, "p": true, "div": true, "table": true,
	"section": true, "article": true, "aside": true, "figure": true,
}

const (
	maxGroupHeadingRunes = 80
	// shortTextBytes bounds the text of an element read as one line or heading.
	shortTextBytes = 400
)

// visibleText is n's text with whitespace collapsed, element boundaries
// read as spaces ("<span>300</span><span>g</span>" is "300 g"). ok is
// false when the text runs past limit bytes; the text is then cut there.
func visibleText(n *html.Node, limit int) (string, bool) {
	var b strings.Builder
	var rec func(*html.Node)
	rec = func(c *html.Node) {
		if b.Len() > limit {
			return
		}
		switch c.Type {
		case html.TextNode:
			b.WriteString(c.Data)
			b.WriteByte(' ')
			return
		case html.ElementNode:
			if pageSkipTags[c.Data] {
				return
			}
		}
		for k := c.FirstChild; k != nil; k = k.NextSibling {
			rec(k)
		}
	}
	rec(n)
	t := strings.Join(strings.Fields(b.String()), " ")
	return t, len(t) <= limit
}

// lineTokens are a line's lower-cased words and numbers.
func lineTokens(s string) []string {
	return strings.FieldsFunc(strings.ToLower(s), func(r rune) bool { return !unicode.IsLetter(r) && !unicode.IsDigit(r) })
}

// lineOverlap is the F1 of two token multisets.
func lineOverlap(a, b []string) float64 {
	if len(a) == 0 || len(b) == 0 {
		return 0
	}
	counts := make(map[string]int, len(b))
	for _, t := range b {
		counts[t]++
	}
	common := 0
	for _, t := range a {
		if counts[t] > 0 {
			counts[t]--
			common++
		}
	}
	if common == 0 {
		return 0
	}
	p, r := float64(common)/float64(len(a)), float64(common)/float64(len(b))
	return 2 * p * r / (p + r)
}

// sameLine scores how surely two texts are one ingredient line: 1 for the
// same words, their overlap when it is at least 0.8, else 0.
func sameLine(a, b []string) float64 {
	if strings.Join(a, " ") == strings.Join(b, " ") {
		return 1
	}
	if f := lineOverlap(a, b); f >= 0.8 {
		return f
	}
	return 0
}

// showsLine scores page text against a known line like sameLine, and
// also takes text that starts like the line and holds all its words, as
// a page line with a remark the structured data leaves out does.
func showsLine(page, line []string) float64 {
	if s := sameLine(page, line); s > 0 {
		return s
	}
	if len(line) == 0 || len(page) == 0 || len(page) > 2*len(line) || page[0] != line[0] {
		return 0
	}
	counts := make(map[string]int, len(page))
	for _, t := range page {
		counts[t]++
	}
	for _, t := range line {
		if counts[t] == 0 {
			return 0
		}
		counts[t]--
	}
	return 0.8
}

// startsWithAmount tells an ingredient line ("2 eggs", "½ cup") from a heading.
func startsWithAmount(s string) bool {
	r, _ := utf8.DecodeRuneInString(s)
	return unicode.IsDigit(r) || strings.ContainsRune("¼½¾⅓⅔⅛⅜⅝⅞", r)
}

func hasBlockDescendant(n *html.Node) bool {
	for c := n.FirstChild; c != nil; c = c.NextSibling {
		if c.Type == html.ElementNode && (pageBlockTags[c.Data] || hasBlockDescendant(c)) {
			return true
		}
	}
	return false
}

// holdsControl tells a control's label ("4 [-] Stück [+]") from a heading.
func holdsControl(n *html.Node) bool {
	for c := n.FirstChild; c != nil; c = c.NextSibling {
		if c.Type == html.ElementNode && (c.Data == "input" || c.Data == "button" || c.Data == "select" || holdsControl(c)) {
			return true
		}
	}
	return false
}

// inLink is true when n's words are a link's (a card title, a unit
// switch): a link takes the reader elsewhere and names no group.
func inLink(n *html.Node) bool {
	for p := n; p != nil; p = p.Parent {
		if p.Type == html.ElementNode && p.Data == "a" {
			return true
		}
	}
	linked, plain := false, false
	var rec func(c *html.Node, inA bool)
	rec = func(c *html.Node, inA bool) {
		if c.Type == html.TextNode && strings.TrimSpace(c.Data) != "" {
			if inA {
				linked = true
			} else if strings.IndexFunc(c.Data, unicode.IsLetter) >= 0 {
				plain = true
			}
		}
		if c.Type == html.ElementNode && c.Data == "a" {
			inA = true
		}
		for k := c.FirstChild; k != nil; k = k.NextSibling {
			rec(k, inA)
		}
	}
	rec(n, false)
	return linked && !plain
}

func nextElementSibling(n *html.Node) *html.Node {
	for s := n.NextSibling; s != nil; s = s.NextSibling {
		if s.Type == html.ElementNode {
			return s
		}
	}
	return nil
}

func firstElementChild(n *html.Node) *html.Node {
	for c := n.FirstChild; c != nil; c = c.NextSibling {
		if c.Type == html.ElementNode {
			return c
		}
	}
	return nil
}

// groupWalker reads a page in reading order and finds the ingredient
// lines it already knows, each under the heading that directly precedes
// its run of lines. Other words between a heading and the lines end it.
type groupWalker struct {
	title   []string
	lines   [][]string
	used    []bool
	section string
	groups  []ingredientGroup
	// inLine counts the unmatched list items being read.
	inLine int
	// words is how many words the lines have, which is what comparing
	// something on the page with them all costs, and left how many more may
	// be read. No recipe comes near the end of it; a page made to have
	// thousands of lines in thousands of places would keep the server busy
	// for minutes.
	words, left int
}

// maxWordsCompared is a second or two of work: a long page with fifty lines
// needs under a tenth of it.
const maxWordsCompared = 12_000_000

func (w *groupWalker) match(tokens []string) (int, float64) {
	w.left -= w.words
	best, bestScore := -1, 0.0
	for i, l := range w.lines {
		if w.used[i] {
			continue
		}
		if s := showsLine(tokens, l); s > bestScore {
			best, bestScore = i, s
		}
	}
	return best, bestScore
}

func (w *groupWalker) visit(n *html.Node) {
	if w.left <= 0 {
		return
	}
	switch n.Type {
	case html.TextNode:
		// Words between a heading and its lines that are not a line
		// (a description, a rating, a card) end the heading.
		if t := strings.TrimSpace(n.Data); w.inLine == 0 && strings.IndexFunc(t, unicode.IsLetter) >= 0 && !startsWithAmount(t) && !w.resemblesLine(lineTokens(t)) {
			w.section = ""
		}
		return
	case html.ElementNode:
		if pageSkipTags[n.Data] {
			return
		}
		if n.Data == "h1" {
			w.section = ""
			return
		}
		if text, short := visibleText(n, shortTextBytes); short && text != "" {
			i, score := w.match(lineTokens(text))
			if i >= 0 && !w.descendantMatches(n, i, score) {
				w.used[i] = true
				w.add(text)
				return
			}
			if w.isGroupHeading(n, text) {
				w.section = w.sectionName(text)
				return
			}
			// A list item the structured data words differently is still
			// a line: its words do not end the group.
			if i < 0 && (n.Data == "li" || n.Data == "tr") && w.resemblesLine(lineTokens(text)) {
				w.inLine++
				defer func() { w.inLine-- }()
			}
		}
	}
	for c := n.FirstChild; c != nil; c = c.NextSibling {
		w.visit(c)
	}
}

// descendantMatches tells whether a block inside n holds line i at least
// as well as n does, so a wrapper around a heading and one line is not
// read as that line. Inline parts of a line (its name) do not count.
func (w *groupWalker) descendantMatches(n *html.Node, i int, score float64) bool {
	for c := n.FirstChild; c != nil && w.left > 0; c = c.NextSibling {
		w.left -= len(w.lines[i])
		if c.Type != html.ElementNode || pageSkipTags[c.Data] {
			continue
		}
		if !pageBlockTags[c.Data] && c.Data != "tr" {
			if w.descendantMatches(c, i, score) {
				return true
			}
			continue
		}
		if t, _ := visibleText(c, shortTextBytes); t != "" && showsLine(lineTokens(t), w.lines[i]) >= score {
			return true
		}
		if w.descendantMatches(c, i, score) {
			return true
		}
	}
	return false
}

// isGroupHeading tells whether n, whose text is text, names the
// ingredient group under it: a heading element, or a short label whose
// next element starts with one of the lines.
func (w *groupWalker) isGroupHeading(n *html.Node, text string) bool {
	if utf8.RuneCountInString(text) > maxGroupHeadingRunes || len(strings.Fields(text)) > 10 ||
		startsWithAmount(text) || strings.IndexFunc(text, unicode.IsLetter) < 0 {
		return false
	}
	if inLink(n) {
		return false
	}
	switch n.Data {
	case "h2", "h3", "h4", "h5", "h6", "dt", "legend", "caption", "th", "strong", "b":
		return true
	}
	if hasBlockDescendant(n) || holdsControl(n) || w.resemblesLine(lineTokens(text)) {
		return false
	}
	next := nextElementSibling(n)
	for depth := 0; next != nil && depth < 6; depth++ {
		if t, short := visibleText(next, shortTextBytes); short && t != "" {
			if i, _ := w.match(lineTokens(t)); i >= 0 {
				return true
			}
		}
		next = firstElementChild(next)
	}
	return false
}

// resemblesLine tells an ingredient line the page words differently
// from its structured data ("Sel fin" for "sel") from a label.
func (w *groupWalker) resemblesLine(tokens []string) bool {
	w.left -= w.words
	for _, l := range w.lines {
		if lineOverlap(tokens, l) >= 0.5 {
			return true
		}
	}
	return false
}

// sectionName is a group heading as its lines' section, without a
// closing colon. A heading over the whole list names no group: the
// generic word ("Ingredients", "Zutaten"), a yield or count ("Für 4
// Portionen", "Ingredients (18)"), or the ingredients word and the
// recipe's own name ("Ingrediënten: Lasagne bolognese").
func (w *groupWalker) sectionName(heading string) string {
	s := strings.TrimSpace(strings.TrimRight(strings.TrimSpace(heading), ":："))
	if genericIngredientsHeadingRe.MatchString(s) || strings.IndexFunc(s, unicode.IsDigit) >= 0 {
		return ""
	}
	if strings.HasSuffix(s, ".") && len(strings.Fields(s)) >= 4 {
		return "" // a sentence of prose over the list
	}
	if m := ingredientsHeadingRe.FindStringIndex(s); m != nil && namesTitle(lineTokens(s[m[1]:]), w.title) {
		return ""
	}
	return s
}

// namesTitle is true when most of the longer words are in the title.
func namesTitle(words, title []string) bool {
	inTitle := map[string]bool{}
	for _, t := range title {
		inTitle[t] = true
	}
	long, hit := 0, 0
	for _, t := range words {
		if utf8.RuneCountInString(t) < 4 {
			continue
		}
		long++
		if inTitle[t] {
			hit++
		}
	}
	return long > 0 && hit*2 >= long
}

func (w *groupWalker) add(line string) {
	if k := len(w.groups); k > 0 && w.groups[k-1].Section == w.section {
		w.groups[k-1].Lines = append(w.groups[k-1].Lines, line)
		return
	}
	w.groups = append(w.groups, ingredientGroup{Section: w.section, Lines: []string{line}})
}

// ingredientGroupsAround reads the groups of a recipe's known ingredient
// lines from the page that shows them (structured data has no groups).
func ingredientGroupsAround(doc *goquery.Document, title string, lines []string) []ingredientGroup {
	w := groupWalker{title: lineTokens(title), lines: make([][]string, len(lines)), used: make([]bool, len(lines)), left: maxWordsCompared}
	for i, l := range lines {
		w.lines[i] = lineTokens(l)
		w.words += len(w.lines[i]) + 1
	}
	for _, n := range doc.Find("body").Nodes {
		w.visit(n)
	}
	if w.left <= 0 {
		return nil
	}
	// The recipe's own name over its lines heads the whole list, unless
	// it is one group among others ("Hertenstoof", "Spruitjes").
	named := map[string]bool{}
	for _, g := range w.groups {
		if g.Section != "" {
			named[g.Section] = true
		}
	}
	if len(named) == 1 {
		for i := range w.groups {
			if sameLine(lineTokens(w.groups[i].Section), w.title) > 0 {
				w.groups[i].Section = ""
			}
		}
	}
	return w.groups
}

// groupLeadRe starts a structured-data line that names a group ("For the
// sauce", "Para la masa", "Für den Teig", "Pour la pâte", "Voor de saus").
var groupLeadRe = regexp.MustCompile(`(?i)^(for|to|para|pour|für|zum|zur|voor)\s`)

// isGroupLine tells a group's name among ingredient lines.
func isGroupLine(t string) bool {
	if t == "" || strings.IndexFunc(t, unicode.IsDigit) >= 0 || len(strings.Fields(t)) > 8 {
		return false
	}
	return strings.HasSuffix(t, ":") || groupLeadRe.MatchString(t)
}

// liftHeaderLines turns the group names some sites list among their
// structured ingredient lines into the following lines' section.
func liftHeaderLines(ings []RecipeClipIngredient) []RecipeClipIngredient {
	isHeader := func(ing RecipeClipIngredient) bool {
		return ing.Quantity == 0 && isGroupLine(strings.TrimSpace(ing.RawText))
	}
	found := false
	for _, ing := range ings {
		found = found || isHeader(ing)
	}
	if !found {
		return ings
	}
	out := make([]RecipeClipIngredient, 0, len(ings))
	section := ""
	for _, ing := range ings {
		if isHeader(ing) {
			section = strings.TrimSpace(strings.TrimRight(strings.TrimSpace(ing.RawText), ":"))
			continue
		}
		ing.Section = section
		out = append(out, ing)
	}
	return out
}

func hasSections(ings []RecipeClipIngredient) bool {
	for _, ing := range ings {
		if ing.Section != "" {
			return true
		}
	}
	return false
}

func rawLines(ings []RecipeClipIngredient) []string {
	out := make([]string, len(ings))
	for i, ing := range ings {
		out[i] = ing.RawText
	}
	return out
}

// withPageSections gives each ingredient the section of the group line it
// matches. It changes nothing unless the page names a group and shows at
// least half of the lines, so a page that is not the lines' source cannot
// put them in sections.
func withPageSections(ings []RecipeClipIngredient, groups []ingredientGroup) []RecipeClipIngredient {
	type groupLine struct {
		section string
		tokens  []string
		used    bool
	}
	var page []groupLine
	named := false
	for _, g := range groups {
		named = named || g.Section != ""
		for _, l := range g.Lines {
			page = append(page, groupLine{section: g.Section, tokens: lineTokens(l)})
		}
	}
	if !named {
		return ings
	}
	sections := make([]string, len(ings))
	found := 0
	for i, ing := range ings {
		tokens := lineTokens(ing.RawText)
		best, bestScore := -1, 0.0
		for j := range page {
			if page[j].used {
				continue
			}
			if s := sameLine(tokens, page[j].tokens); s > bestScore {
				best, bestScore = j, s
			}
		}
		if best >= 0 {
			page[best].used = true
			sections[i] = page[best].section
			found++
		}
	}
	if found*2 < len(ings) {
		return ings
	}
	out := append([]RecipeClipIngredient(nil), ings...)
	for i := range out {
		out[i].Section = sections[i]
	}
	return out
}

type outlineKind int

const (
	outlineHeading outlineKind = iota
	outlineList
	outlineParagraph
)

// outlineBlock is one block of a page's main text in reading order: a
// heading, a list or a paragraph.
type outlineBlock struct {
	Kind outlineKind
	// Level ranks a heading: 1-6 for h1-h6, 7 for a paragraph that is
	// only bold text ("Para empanar").
	Level int
	Text  string
	Items []string
	// Links counts the items that are nothing but a link.
	Links int
}

const boldHeadingLevel = 7

// pageOutline reads the page as headings, lists and paragraphs.
func pageOutline(doc *goquery.Document) []outlineBlock {
	var out []outlineBlock
	var rec func(n *html.Node)
	rec = func(n *html.Node) {
		if n.Type != html.ElementNode {
			for c := n.FirstChild; c != nil; c = c.NextSibling {
				rec(c)
			}
			return
		}
		if pageSkipTags[n.Data] || n.Data == "footer" || n.Data == "form" {
			return
		}
		switch n.Data {
		case "h1", "h2", "h3", "h4", "h5", "h6":
			text, _ := visibleText(n, 1<<12)
			out = append(out, outlineBlock{Kind: outlineHeading, Level: int(n.Data[1] - '0'), Text: text})
			return
		case "ul", "ol":
			var items []string
			links := 0
			for c := n.FirstChild; c != nil; c = c.NextSibling {
				if c.Type == html.ElementNode && c.Data == "li" {
					if t, _ := visibleText(c, 1<<12); t != "" {
						items = append(items, t)
						if linkOnly(c) {
							links++
						}
					}
				}
			}
			out = append(out, outlineBlock{Kind: outlineList, Items: items, Links: links})
			return
		case "p":
			text, _ := visibleText(n, 1<<14)
			if text == "" {
				return
			}
			if boldOnly(n) && utf8.RuneCountInString(text) <= maxGroupHeadingRunes {
				out = append(out, outlineBlock{Kind: outlineHeading, Level: boldHeadingLevel, Text: text})
				return
			}
			if blocks := paragraphBlocks(n); blocks != nil {
				out = append(out, blocks...)
				return
			}
			out = append(out, outlineBlock{Kind: outlineParagraph, Text: text})
			return
		}
		for c := n.FirstChild; c != nil; c = c.NextSibling {
			rec(c)
		}
	}
	for _, n := range doc.Find("body").Nodes {
		rec(n)
	}
	return out
}

// linkOnly is true when every word of n sits in a link.
func linkOnly(n *html.Node) bool {
	if n.Type == html.TextNode {
		return strings.TrimSpace(n.Data) == ""
	}
	if n.Type == html.ElementNode && (n.Data == "a" || pageSkipTags[n.Data]) {
		return true
	}
	for c := n.FirstChild; c != nil; c = c.NextSibling {
		if !linkOnly(c) {
			return false
		}
	}
	return true
}

// boldOnly is true when every word of n sits in bold (<strong>, <b>).
func boldOnly(n *html.Node) bool {
	bold, plain := false, false
	var rec func(c *html.Node, inBold bool)
	rec = func(c *html.Node, inBold bool) {
		if c.Type == html.TextNode && strings.TrimSpace(c.Data) != "" {
			if inBold {
				bold = true
			} else {
				plain = true
			}
		}
		if c.Type == html.ElementNode && (c.Data == "strong" || c.Data == "b") {
			inBold = true
		}
		for k := c.FirstChild; k != nil; k = k.NextSibling {
			rec(k, inBold)
		}
	}
	rec(n, false)
	return bold && !plain
}

// headingTitled finds the headings whose words, without a closing colon,
// match re and run to at most maxWords words.
func headingTitled(b outlineBlock, re *regexp.Regexp, maxWords int) bool {
	t := strings.TrimSpace(strings.TrimRight(b.Text, ":： "))
	return b.Kind == outlineHeading && len(strings.Fields(t)) <= maxWords && re.MatchString(t)
}

// endsSection tells whether heading b closes the part a heading of level
// opened: a heading of the same or a higher rank. Under a bold label,
// any real heading closes it.
func endsSection(b outlineBlock, level int) bool {
	if level == boldHeadingLevel {
		return b.Level < boldHeadingLevel
	}
	return b.Level <= level
}

// anchoredIngredientLines reads the lists under a page's ingredients
// heading ("Ingredientes", "Zutaten für 4 Personen"), passing the group
// labels between them, up to the method heading or the next heading of
// the same rank. It is how a page without structured data shows them.
func anchoredIngredientLines(outline []outlineBlock) []string {
	for i, anchor := range outline {
		if !headingTitled(anchor, ingredientsHeadingRe, 8) {
			continue
		}
		var lines []string
		for _, b := range outline[i+1:] {
			if b.Kind == outlineHeading && (endsSection(b, anchor.Level) || headingTitled(b, methodHeadingRe, 12)) {
				break
			}
			if b.Kind == outlineList {
				lines = append(lines, b.Items...)
			}
		}
		if len(lines) > 0 {
			return lines
		}
	}
	return nil
}

// anchoredMethod reads the steps under a page's method heading
// ("Zubereitung", "Cómo hacer croquetas") through the subheadings below
// it, up to the notes. A heading over the ingredients as well is the
// whole recipe's, not the method's. A page with no method heading shows
// its steps right after the ingredients, in sections of their own
// ("Hacemos la masa", "Horneamos") under the same parent heading.
func anchoredMethod(outline []outlineBlock) []string {
	for i, anchor := range outline {
		if !headingTitled(anchor, methodHeadingRe, 12) {
			continue
		}
		if steps, ok := stepsUnder(outline[i+1:], func(b outlineBlock) bool { return endsSection(b, anchor.Level) }); ok && len(steps) > 0 {
			return steps
		}
	}
	for i, anchor := range outline {
		if !headingTitled(anchor, ingredientsHeadingRe, 8) || anchor.Level == boldHeadingLevel {
			continue
		}
		end := len(outline)
		for j := i + 1; j < len(outline); j++ {
			if b := outline[j]; b.Kind == outlineHeading && b.Level <= anchor.Level {
				end = j
				break
			}
		}
		if end == len(outline) {
			return nil
		}
		steps, _ := stepsUnder(outline[end:], func(b outlineBlock) bool { return b.Level < anchor.Level })
		return steps
	}
	return nil
}

// stepsUnder reads a method's blocks up to the heading ends picks, or the
// notes: its list items, or its paragraphs when no list reads as steps
// (a list of short words is the post's tags). ok is false when the part
// holds the ingredients heading, so it is not the method.
func stepsUnder(blocks []outlineBlock, ends func(outlineBlock) bool) (steps []string, ok bool) {
	var items, paragraphs []string
	for _, b := range blocks {
		switch b.Kind {
		case outlineHeading:
			if ends(b) || headingTitled(b, notesHeadingRe, 6) {
				return pickSteps(items, paragraphs), true
			}
			if headingTitled(b, ingredientsHeadingRe, 8) {
				return nil, false
			}
		case outlineList:
			if readsAsSteps(b.Items) && b.Links*2 < len(b.Items) {
				items = append(items, b.Items...)
			}
		case outlineParagraph:
			paragraphs = append(paragraphs, b.Text)
		}
	}
	return pickSteps(items, paragraphs), true
}

func pickSteps(items, paragraphs []string) []string {
	if len(items) > 0 {
		return items
	}
	return paragraphs
}

// readsAsSteps tells a list of method steps from a list of tags: some
// item is a phrase of three words or more.
func readsAsSteps(items []string) bool {
	for _, it := range items {
		if len(strings.Fields(it)) >= 3 {
			return true
		}
	}
	return false
}
