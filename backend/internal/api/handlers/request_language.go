package handlers

import (
	"net/http"
	"strconv"
	"strings"

	"github.com/mitlist-app/mitlist/pkg/validation"
)

// requestLanguage is the app language a request asks for in Accept-Language:
// the supported one (validation.SupportedLanguages) with the highest weight,
// empty when none is. The app sends its UI language; a browser sends its
// reader's list.
func requestLanguage(r *http.Request) string {
	best, bestWeight := "", 0.0
	for _, part := range strings.Split(r.Header.Get("Accept-Language"), ",") {
		tag, params, _ := strings.Cut(part, ";")
		weight := 1.0
		if value, ok := strings.CutPrefix(strings.TrimSpace(params), "q="); ok {
			parsed, err := strconv.ParseFloat(value, 64)
			if err != nil {
				continue
			}
			weight = parsed
		}
		base, _, _ := strings.Cut(strings.ToLower(strings.TrimSpace(tag)), "-")
		if weight > bestWeight && validation.Language(base, "language") == nil {
			best, bestWeight = base, weight
		}
	}
	return best
}
