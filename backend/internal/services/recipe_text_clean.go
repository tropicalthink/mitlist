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
