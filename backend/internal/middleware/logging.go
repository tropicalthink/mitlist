package middleware

import (
	"context"
	"net/http"
	"time"

	"github.com/mitlist-app/mitlist/pkg/logger"
)

// LoggingMiddleware logs structured request details using zerolog.
func LoggingMiddleware() func(next http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			start := time.Now()
			rec := &logRecorder{ResponseWriter: w, statusCode: http.StatusOK}
			user := &signedInUser{}
			next.ServeHTTP(rec, r.WithContext(context.WithValue(r.Context(), signedInUserKey{}, user)))
			duration := time.Since(start)

			// The request logger already carries the request id, method and
			// path (logger.Middleware), so the line adds only the outcome.
			log := logger.FromContext(r.Context())
			userID := user.id
			if userID == "" {
				userID = "anonymous"
			}

			event := log.Info()
			if rec.statusCode >= 500 {
				// The underlying error is captured richer via api.WriteError;
				// skip the bridge so this summary line doesn't collapse every
				// 5xx into one badly-grouped GlitchTip issue.
				event = log.Error().Bool(logger.SentrySkipField, true)
			} else if rec.statusCode >= 400 {
				event = log.Warn()
			}

			event.
				Int("status", rec.statusCode).
				Dur("duration", duration).
				Str("user_id", userID).
				Msg("http_request")
		})
	}
}

type logRecorder struct {
	http.ResponseWriter
	statusCode int
}

func (lr *logRecorder) WriteHeader(code int) {
	lr.statusCode = code
	lr.ResponseWriter.WriteHeader(code)
}

// Flush delegates to the underlying writer so SSE/streaming handlers work.
func (lr *logRecorder) Flush() {
	if f, ok := lr.ResponseWriter.(http.Flusher); ok {
		f.Flush()
	}
}

// Unwrap exposes the underlying writer for http.NewResponseController.
func (lr *logRecorder) Unwrap() http.ResponseWriter {
	return lr.ResponseWriter
}
