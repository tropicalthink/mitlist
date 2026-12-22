package services

import (
	"regexp"
	"strconv"
	"strings"
)

var (
	// A number before a word that counts people or portions, in five
	// languages: "4 servings", "für 4 Personen", "6 personnes", "4-6
	// raciones", "4 porties".
	servingsNearWordRe = regexp.MustCompile(`(?i)(\d+)(?:\s*(?:[-–—]|to|or|à|a|ou|o|bis|oder|tot|of)\s*\d+)?\s*(?:servings?|serving\(s\)|portions?|people|persons?|portionen|personen|pers\.?|personnes?|parts|raciones|porciones|personas|comensales|porties)\b`)
	// "Serves 4", "Für 4", "Pour 6", "Para 4", "Voor 4".
	servingsAfterWordRe = regexp.MustCompile(`(?i)\b(?:serves|feeds|für|pour|para|voor)\s+(\d+)`)
	// A size, not a count: 9x5", 13" x 18", 20 cm.
	servingsSizeRe = regexp.MustCompile(`\d+\s*(?:x|×|"|″|”|''|-inch|inch|in\b|cm\b)`)
	// "about 2 dozen pancakes", "1 Dutzend".
	servingsDozenRe = regexp.MustCompile(`(?i)(?:(\d+)|\b(?:a|one|ein|une|una|een))\s*(?:dozen|dutzend|douzaines?|docenas?|dozijn)\b`)
	servingsDigitRe = regexp.MustCompile(`\d+`)
	servingsWordRe  = regexp.MustCompile(`(?i)^\s*(?:makes\s+)?([\p{L}]+)\b`)
)

var servingsNumberWords = map[string]int{
	"one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12,
	"ein": 1, "eine": 1, "zwei": 2, "drei": 3, "vier": 4, "fünf": 5, "sechs": 6, "acht": 8, "zehn": 10, "zwölf": 12,
	"un": 1, "une": 1, "deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "huit": 8, "dix": 10, "douze": 12,
	"uno": 1, "una": 1, "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5, "seis": 6, "ocho": 8, "diez": 10, "doce": 12,
	"een": 1, "twee": 2, "drie": 3, "vijf": 5, "zes": 6, "tien": 10, "twaalf": 12,
}

// servingsCount reads how many servings a recipe's yield names: the number
// next to a word for people or portions first ("9 slices, 4 serving(s)" is
// 4; "8-10 servings" is 8), else the first number that is not a size
// ("one 9x5\" loaf" is one), else a number word ("ten rolls"). Nil when the
// yield names no count.
func servingsCount(yield string) *int {
	y := strings.TrimSpace(yield)
	if y == "" {
		return nil
	}
	pick := func(s string) *int {
		n, err := strconv.Atoi(s)
		if err != nil || n <= 0 || n > 500 {
			return nil
		}
		return &n
	}
	if m := servingsNearWordRe.FindStringSubmatch(y); m != nil {
		return pick(m[1])
	}
	if m := servingsAfterWordRe.FindStringSubmatch(y); m != nil {
		return pick(m[1])
	}
	if m := servingsDozenRe.FindStringSubmatch(y); m != nil {
		dozens := 1
		if m[1] != "" {
			dozens, _ = strconv.Atoi(m[1])
		}
		return pick(strconv.Itoa(dozens * 12))
	}
	sizes := servingsSizeRe.FindAllStringIndex(y, -1)
	for _, loc := range servingsDigitRe.FindAllStringIndex(y, -1) {
		inSize := false
		for _, s := range sizes {
			if loc[0] >= s[0] && loc[0] < s[1] {
				inSize = true
				break
			}
		}
		if !inSize {
			return pick(y[loc[0]:loc[1]])
		}
	}
	if m := servingsWordRe.FindStringSubmatch(y); m != nil {
		if n, ok := servingsNumberWords[strings.ToLower(m[1])]; ok {
			return &n
		}
	}
	return nil
}
