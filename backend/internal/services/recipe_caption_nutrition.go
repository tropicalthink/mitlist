package services

import (
	"regexp"
	"strconv"
	"strings"
)

// ------------------------------------------------------------------
// Nutrition written in a caption
//
// "Per serving: 520 kcal, 53g protein, 40g carbs", "Calories - 375 /
// Protein - 53g", "Nährwerte pro Portion: 612 kcal | 45 g Eiweiß". Only a
// text that names its calories is read, and only the lines around them, so
// "30 g protein powder" among the ingredients is never a value.
// ------------------------------------------------------------------

const captionNumber = `(\d+(?:[.,]\d+)?)`

var (
	captionEnergyRe = regexp.MustCompile(`(?i)` + captionNumber + `\s*(?:kcals?|calories|cals?|kalorien|calor[ií]as|calorie[ëe]n)\b|\b(?:kcals?|calories|cals|kalorien|calor[ií]as|calorie[ëe]n)[^\d\n]{0,24}` + captionNumber)
	// A total for the whole pan is not a serving's.
	captionTotalRe = regexp.MustCompile(`(?i)\b(?:total|whole|entire|insgesamt|gesamt|en tout|en total|totaal)\b`)

	captionMacros = []struct {
		key           string
		before, after *regexp.Regexp
	}{
		captionMacro("proteinContent", `proteins?|eiwei(?:ß|ss)|prot[ée]ines?|prote[ií]nas?|eiwit(?:ten)?`),
		captionMacro("carbohydrateContent", `carbs?|carbohydrates?|kohlenhydrate?n?|glucides|carbohidratos|hidratos|koolhydraten`),
		captionMacro("saturatedFatContent", `saturated fat|saturates|gesättigte fettsäuren|grasas saturadas|verzadigd vet`),
		captionMacro("fatContent", `fats?|fett|lipides|grasas?|vet(?:ten)?`),
		captionMacro("fiberContent", `fib(?:er|re)s?|ballaststoffe|fibras?|vezels`),
		captionMacro("sugarContent", `sugars?|zucker|sucres|az[úu]cares|suikers?`),
	}
)

func captionMacro(key, words string) struct {
	key           string
	before, after *regexp.Regexp
} {
	return struct {
		key           string
		before, after *regexp.Regexp
	}{
		key: key,
		// "53g protein", "53 g de protéines"
		before: regexp.MustCompile(`(?i)` + captionNumber + `\s*(?:g|grams?|gr)\.?\s*(?:of\s+|de\s+|d['’])?(?:` + words + `)(?:[^\p{L}]|$)`),
		// "Protein - 53g", "Protein: 53"
		after: regexp.MustCompile(`(?i)(?:^|[^\p{L}])(?:` + words + `)\s*[:=–-]\s*` + captionNumber),
	}
}

// captionNutrition reads a caption's nutrition; nil when it names none.
func captionNutrition(text string) map[string]string {
	text = cleanCaption(text)
	loc := captionEnergyRe.FindStringSubmatchIndex(text)
	if loc == nil {
		return nil
	}
	near := func(n int) string { return aroundBytes(text, loc[0]-n, loc[1]+n) }
	if captionTotalRe.MatchString(near(24)) {
		return nil
	}
	written := ""
	for _, g := range [][2]int{{2, 3}, {4, 5}} {
		if loc[g[0]] >= 0 {
			written = text[loc[g[0]]:loc[g[1]]]
		}
	}
	kcal, err := strconv.ParseFloat(strings.ReplaceAll(written, ",", "."), 64)
	if err != nil {
		return nil
	}
	if kcal < 10 && len(written) == 5 {
		kcal *= 1000 // "1,050 kcal"
	}
	if kcal < 20 || kcal > 4000 {
		return nil
	}
	out := map[string]string{"calories": strconv.Itoa(int(kcal+0.5)) + " kcal"}
	around := near(160)
	for _, m := range captionMacros {
		found := m.before.FindStringSubmatch(around)
		if found == nil {
			found = m.after.FindStringSubmatch(around)
		}
		if found != nil {
			out[m.key] = strings.ReplaceAll(found[1], ",", ".") + " g"
		}
	}
	return out
}

// aroundBytes is text[from:to] kept inside the text and on whole letters.
func aroundBytes(text string, from, to int) string {
	return strings.ToValidUTF8(text[max(from, 0):min(to, len(text))], "")
}
