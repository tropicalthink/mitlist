package middleware

import (
	"context"
	"net/http"
	"strings"
	"time"
)

// RequestDeadline ends what a request is doing before the server's write
// timeout (30 s) would close the connection without an answer.
const RequestDeadline = 25 * time.Second

// Deadline bounds everything a request waits for. A database that stopped
// answering otherwise held each request, and its connection, for as long as
// the phone kept waiting; now it is told to try again. An event stream has
// no end.
func Deadline(limit time.Duration) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.Method == http.MethodGet && strings.HasSuffix(r.URL.Path, "/events") {
				next.ServeHTTP(w, r)
				return
			}
			ctx, cancel := context.WithTimeout(r.Context(), limit)
			defer cancel()
			next.ServeHTTP(w, r.WithContext(ctx))
		})
	}
}
