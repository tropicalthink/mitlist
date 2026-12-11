package middleware

import (
	"net/http"
	"net/url"
	"strings"

	"github.com/mitlist-app/mitlist/internal/api"
)

// RejectNULQuery refuses a request whose query string carries U+0000 (%00):
// PostgreSQL text cannot hold it, so a search for one failed at the database
// with a 500. Request bodies get the same check in the handlers' decoder.
func RejectNULQuery(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.Contains(r.URL.RawQuery, "%00") || strings.ContainsRune(r.URL.RawQuery, 0) {
			if q, err := url.ParseQuery(r.URL.RawQuery); err != nil || queryHoldsNUL(q) {
				api.WriteError(w, &api.ValidationError{Message: "query must not contain NUL characters"})
				return
			}
		}
		next.ServeHTTP(w, r)
	})
}

func queryHoldsNUL(q url.Values) bool {
	for k, vs := range q {
		if strings.ContainsRune(k, 0) {
			return true
		}
		for _, v := range vs {
			if strings.ContainsRune(v, 0) {
				return true
			}
		}
	}
	return false
}
