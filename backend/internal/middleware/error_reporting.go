package middleware

import (
	"net/http"

	"github.com/getsentry/sentry-go"

	"github.com/mitlist-app/mitlist/internal/api"
)

// ErrorReportingScope tags the request's Sentry scope with its request id and
// hands that scope to api.WriteError, so a panic or a 5xx report names the
// request it came from and matches its log line. Mount it right after
// sentryhttp. With reporting off (no DSN) it does nothing.
func ErrorReportingScope(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		hub := sentry.GetHubFromContext(r.Context())
		if hub == nil || hub.Client() == nil {
			next.ServeHTTP(w, r)
			return
		}
		if id := GetRequestID(r.Context()); id != "" {
			hub.Scope().SetTag("request_id", id)
		}
		next.ServeHTTP(api.ReportErrorsTo(w, hub), r)
	})
}
