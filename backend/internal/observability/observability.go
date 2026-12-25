// Package observability wires the backend into Sentry/GlitchTip for error
// reporting and (optionally) performance tracing. It is a no-op unless a DSN is
// configured, so a fresh self-host runs cleanly without it.
package observability

import (
	"net/http"
	"regexp"
	"strings"
	"time"

	"github.com/getsentry/sentry-go"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/watch"
)

// keptHeaders are the only request headers a report keeps: enough to read
// the request, nothing that identifies or authenticates the person.
var keptHeaders = map[string]struct{}{
	"accept":           {},
	"content-length":   {},
	"content-type":     {},
	"host":             {},
	"x-mitlist-client": {},
	"x-request-id":     {},
}

var (
	emailPattern = regexp.MustCompile(`[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}`)
	// secretPath matches a path segment that is itself a secret: an invite
	// code or a shared-recipe token.
	secretPath = regexp.MustCompile(`/(invites|join|r|shared-recipes)/[^/?#\s]+`)
)

// Init configures the Sentry/GlitchTip SDK from config. It returns a flush
// function to defer on shutdown, whether reporting was enabled, and any init
// error (so the caller can log it once the logger exists). An empty DSN
// disables reporting and returns a no-op flush.
func Init(cfg *config.Config, version string) (flush func(), enabled bool, err error) {
	noop := func() {}
	dsn := cfg.ErrorReportingDSN()
	if dsn == "" {
		return noop, false, nil
	}

	release := cfg.SentryRelease
	if release == "" {
		release = version
	}

	initErr := sentry.Init(sentry.ClientOptions{
		Dsn:              dsn,
		Environment:      cfg.Environment,
		Release:          release,
		ServerName:       cfg.SentryServerName,
		Debug:            cfg.SentryDebug,
		AttachStacktrace: true,
		EnableTracing:    cfg.SentryTracesSampleRate > 0,
		TracesSampleRate: cfg.SentryTracesSampleRate,
		SendDefaultPII:   false,
		BeforeSend:       scrubEvent,
		HTTPTransport:    deliveries{http.DefaultTransport},
		// The SDK counts what it leaves out (every request, as none is
		// traced) and sends that count by itself every half minute. GlitchTip
		// answers 400 to an envelope without a report in it, and deliveries
		// took that for reports not arriving while every one of them did.
		DisableClientReports: true,
	})
	if initErr != nil {
		return noop, false, initErr
	}
	watch.Here().InUse(watch.ErrorReports, 0, nil)

	return func() { sentry.Flush(2 * time.Second) }, true, nil
}

// scrubEvent strips what a report must not carry before it leaves the host:
// request bodies (the SDK buffers up to 10 KB of every request body, a
// password included), query strings, cookies, every header but a short
// allowlist, the user's email, IP and name (the id stays), email addresses
// anywhere in the text, and invite codes or share tokens in paths.
func scrubEvent(event *sentry.Event, _ *sentry.EventHint) *sentry.Event {
	if r := event.Request; r != nil {
		r.Data = ""
		r.QueryString = ""
		r.Cookies = ""
		r.Env = nil
		for name := range r.Headers {
			if _, ok := keptHeaders[strings.ToLower(name)]; !ok {
				delete(r.Headers, name)
			}
		}
		r.URL = scrubText(r.URL)
	}
	event.User = sentry.User{ID: event.User.ID}
	event.Message = scrubText(event.Message)
	event.Transaction = scrubText(event.Transaction)
	for i := range event.Exception {
		event.Exception[i].Value = scrubText(event.Exception[i].Value)
	}
	for k, v := range event.Tags {
		event.Tags[k] = scrubText(v)
	}
	for _, c := range event.Contexts {
		for k, v := range c {
			c[k] = scrubValue(v)
		}
	}
	for _, b := range event.Breadcrumbs {
		b.Message = scrubText(b.Message)
		for k, v := range b.Data {
			b.Data[k] = scrubValue(v)
		}
	}
	return event
}

func scrubText(s string) string {
	s = emailPattern.ReplaceAllString(s, "[email]")
	return secretPath.ReplaceAllString(s, "/$1/[redacted]")
}

func scrubValue(v any) any {
	switch t := v.(type) {
	case string:
		return scrubText(t)
	case map[string]any:
		for k, inner := range t {
			t[k] = scrubValue(inner)
		}
		return t
	case []any:
		for i, inner := range t {
			t[i] = scrubValue(inner)
		}
		return t
	default:
		return v
	}
}
