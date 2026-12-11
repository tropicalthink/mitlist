package services

import (
	"html"
	"regexp"
	"strings"
)

var (
	htmlLineBreakRe = regexp.MustCompile(`(?i)<br\s*/?>|</(?:p|li|div|h[1-6])>`)
	htmlTagRe       = regexp.MustCompile(`</?[a-zA-Z][^<>]*>`)
	inlineSpaceRe   = regexp.MustCompile(`[ \t\x{00a0}\x{202f}]+`)
)

// plainText turns a string a page put in its structured data into what a
// person reads on the page. Sites write HTML into JSON-LD: entities, often
// escaped twice ("&amp;nbsp;"), and tags ("<br />", "<b>"). A line break
// tag becomes a new line; other tags go; runs of spaces become one.
func plainText(s string) string {
	for i := 0; i < 2 && strings.Contains(s, "&"); i++ {
		s = html.UnescapeString(s)
	}
	if strings.Contains(s, "<") {
		s = htmlLineBreakRe.ReplaceAllString(s, "\n")
		s = htmlTagRe.ReplaceAllString(s, "")
	}
	s = inlineSpaceRe.ReplaceAllString(s, " ")
	lines := strings.Split(s, "\n")
	for i, l := range lines {
		lines[i] = strings.TrimSpace(l)
	}
	return strings.TrimSpace(strings.Join(lines, "\n"))
}

// plainTextTree applies plainText to every string in decoded structured
// data, so each field reads clean whatever path it is read by.
func plainTextTree(v any) any {
	switch vv := v.(type) {
	case string:
		return plainText(vv)
	case map[string]any:
		out := make(map[string]any, len(vv))
		for k, x := range vv {
			out[k] = plainTextTree(x)
		}
		return out
	case []any:
		out := make([]any, len(vv))
		for i, x := range vv {
			out[i] = plainTextTree(x)
		}
		return out
	}
	return v
}

var (
	stepAsideLabelRe = regexp.MustCompile(`^(?i)(notes?|tips?|storage( information)?|store|storing|tools|equipment|make[- ]ahead|leftovers|freezing|substitutions?|tipps?|hinweis|aufbewahrung|astuces?|conseils?|anti-gaspi|notas?|consejos?|trucos?|conservaci[oó]n|opmerking|bewaren|bewaartips?)\s*:`)
	stepCrossRefRe   = regexp.MustCompile(`(?i)\b(bekijk|check out|see|watch|schau|regarde[zr]?|voir|mira[r]?|ver)\b.*\b(recept|recipe|rezept|recette|receta|v[ií]deo)`)
)

// withoutStepAsides drops what pages put among their steps that is not a
// step: a labelled note ("Note:", "Tipp:", "Astuce :", "Nota:",
// "Bewaartip:") and, at the end, a pointer to
// another recipe or the video. Steps are separated by a blank line.
func withoutStepAsides(md string) string {
	steps := strings.Split(md, "\n\n")
	out := steps[:0]
	for _, st := range steps {
		t := strings.TrimSpace(st)
		if stepAsideLabelRe.MatchString(t) {
			continue
		}
		out = append(out, st)
	}
	for len(out) > 1 {
		last := strings.TrimSpace(out[len(out)-1])
		if len(last) < 200 && stepCrossRefRe.MatchString(last) {
			out = out[:len(out)-1]
			continue
		}
		break
	}
	return strings.Join(out, "\n\n")
}
