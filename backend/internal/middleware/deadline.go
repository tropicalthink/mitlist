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
//
// A change that has begun runs to its end although the phone hangs up (a
// lift, an app put away): cut off half way it was saved, but the housemates'
// notification, the next turn or the line it charged were not, and the
// phone's next try finds it done and leaves them out for good.
func Deadline(limit time.Duration) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.Method == http.MethodGet && strings.HasSuffix(r.URL.Path, "/events") {
				next.ServeHTTP(w, r)
				return
			}
			ctx := r.Context()
			if isMutation(r.Method) {
				ctx = context.WithoutCancel(ctx)
			}
			ctx, cancel := context.WithTimeout(ctx, limit)
			defer cancel()
			next.ServeHTTP(w, r.WithContext(ctx))
		})
	}
}
