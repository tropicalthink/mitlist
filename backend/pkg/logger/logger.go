package logger

import (
	"context"
	"io"
	"net/http"
	"os"
	"strings"
	"time"

	"github.com/rs/zerolog"
)

// Logger is a thin wrapper around zerolog.Logger.
type Logger struct {
	zerolog.Logger
}

// Option configures New.
type Option func(*options)

type options struct {
	sentryBridge bool
	level        string
}

// WithSentryBridge forwards Error-and-above log events to Sentry/GlitchTip as
// issues. It only has an effect once sentry.Init has been called; otherwise the
// forwarded events are silently dropped by the SDK.
func WithSentryBridge() Option {
	return func(o *options) { o.sentryBridge = true }
}

// WithLevel sets the lowest level written, as LOG_LEVEL names it: debug,
// info, warn (or warning), error or fatal, in any case. Empty keeps the
// environment's level.
func WithLevel(name string) Option {
	return func(o *options) { o.level = name }
}

// New creates a new Logger configured for the given environment.
//   - "dev" or "development": pretty console output, Debug level.
//   - anything else (e.g. "prod", "production"): JSON output, Info level.
//
// WithLevel overrides the level. Pass WithSentryBridge() to additionally
// forward errors to Sentry/GlitchTip.
func New(env string, opts ...Option) *Logger {
	var cfg options
	for _, o := range opts {
		o(&cfg)
	}

	var out io.Writer
	level := zerolog.InfoLevel
	switch env {
	case "dev", "development":
		level = zerolog.DebugLevel
		out = zerolog.ConsoleWriter{
			Out:        os.Stdout,
			TimeFormat: time.RFC3339,
			NoColor:    false,
		}
	default:
		out = os.Stdout
	}
	named, known := parseLevel(cfg.level)
	if known {
		level = named
	}
	zerolog.SetGlobalLevel(level)

	if cfg.sentryBridge {
		// The bridge writer receives the same serialized JSON as the primary
		// writer, so it captures full structured fields regardless of env.
		out = zerolog.MultiLevelWriter(out, newSentryWriter())
	}

	zlog := zerolog.New(out).With().Timestamp().Logger()
	if !known && strings.TrimSpace(cfg.level) != "" {
		zlog.Warn().Str("log_level", cfg.level).Str("using", level.String()).Msg("unknown LOG_LEVEL")
	}
	return &Logger{Logger: zlog}
}

func parseLevel(name string) (zerolog.Level, bool) {
	name = strings.ToLower(strings.TrimSpace(name))
	if name == "warning" {
		name = "warn"
	}
	if name == "" {
		return zerolog.NoLevel, false
	}
	level, err := zerolog.ParseLevel(name)
	return level, err == nil
}

// WithError returns a new Logger with the error field attached.
func (l *Logger) WithError(err error) *Logger {
	return &Logger{Logger: l.With().AnErr(zerolog.ErrorFieldName, err).Logger()}
}

// WithField returns a new Logger with an additional string field attached.
func (l *Logger) WithField(key, value string) *Logger {
	return &Logger{Logger: l.With().Str(key, value).Logger()}
}

// contextKey is a private type to avoid context key collisions.
type contextKey struct{}

var loggerCtxKey = &contextKey{}

// ToContext injects the provided Logger into the context.
func ToContext(ctx context.Context, l *Logger) context.Context {
	return context.WithValue(ctx, loggerCtxKey, l)
}

// FromContext retrieves the Logger from the context.
// If no Logger is present, a no-op logger is returned.
func FromContext(ctx context.Context) *Logger {
	if l, ok := ctx.Value(loggerCtxKey).(*Logger); ok {
		return l
	}
	nop := zerolog.Nop()
	return &Logger{Logger: nop}
}

// Middleware returns an HTTP middleware that injects a request-scoped Logger
// into the request context. The logger is enriched with the request ID (from
// the X-Request-ID header if present) and basic request metadata.
func Middleware(l *Logger) func(next http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			reqID := r.Header.Get("X-Request-ID")
			reqLogger := l.With().
				Str("request_id", reqID).
				Str("method", r.Method).
				Str("path", r.URL.Path).
				Logger()

			next.ServeHTTP(w, r.WithContext(ToContext(r.Context(), &Logger{Logger: reqLogger})))
		})
	}
}
