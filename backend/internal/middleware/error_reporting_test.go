package middleware

import (
	"bytes"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"

	"github.com/getsentry/sentry-go"
	sentryhttp "github.com/getsentry/sentry-go/http"
	"github.com/rs/zerolog"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// captureEvents points the global hub at a client that keeps events instead
// of sending them, for the length of the test.
func captureEvents(t *testing.T) func() []*sentry.Event {
	t.Helper()
	var mu sync.Mutex
	var events []*sentry.Event
	client, err := sentry.NewClient(sentry.ClientOptions{
		Dsn: "https://public@example.invalid/1",
		BeforeSend: func(e *sentry.Event, _ *sentry.EventHint) *sentry.Event {
			mu.Lock()
			events = append(events, e)
			mu.Unlock()
			return nil
		},
	})
	if err != nil {
		t.Fatal(err)
	}
	hub := sentry.CurrentHub()
	prev := hub.Client()
	hub.BindClient(client)
	t.Cleanup(func() { hub.BindClient(prev) })
	return func() []*sentry.Event {
		mu.Lock()
		defer mu.Unlock()
		return append([]*sentry.Event(nil), events...)
	}
}

func reportingStack(h http.Handler) http.Handler {
	inner := sentryhttp.New(sentryhttp.Options{Repanic: false}).Handle(ErrorReportingScope(h))
	return RequestID(inner)
}

func TestErrorReportingScope_5xxCarriesRequestID(t *testing.T) {
	events := captureEvents(t)
	h := reportingStack(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		api.WriteError(w, errors.New("db is down"))
	}))
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/v1/lists", nil))

	got := events()
	if len(got) != 1 {
		t.Fatalf("want 1 event, got %d", len(got))
	}
	id := rec.Header().Get("X-Request-ID")
	if id == "" || got[0].Tags["request_id"] != id {
		t.Fatalf("event request_id = %q, response id %q", got[0].Tags["request_id"], id)
	}
	if got[0].Request == nil || !strings.HasSuffix(got[0].Request.URL, "/api/v1/lists") {
		t.Fatalf("event has no request: %+v", got[0].Request)
	}
}

func TestErrorReportingScope_IdempotentWriteStillCarriesRequestID(t *testing.T) {
	events := captureEvents(t)
	// The idempotency middleware hands the handler a buffer, not w.
	h := reportingStack(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		buf := newBufferedResponse()
		api.WriteError(api.ReportErrorsTo(buf, api.ReportingHub(w)), errors.New("insert failed"))
		buf.copyTo(w, buf.status)
	}))
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/v1/lists/ops", nil))
	got := events()
	if len(got) != 1 || got[0].Tags["request_id"] != rec.Header().Get("X-Request-ID") {
		t.Fatalf("want one event tagged with the request id, got %+v", got)
	}
}

func TestErrorReportingScope_OffWithoutClient(t *testing.T) {
	var seen http.ResponseWriter
	h := reportingStack(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { seen = w }))
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/", nil))
	if api.ReportingHub(seen) != nil {
		t.Fatal("a writer without a configured client must not carry a hub")
	}
}

func TestLoggingMiddleware_LogsTheServerMadeRequestID(t *testing.T) {
	var buf bytes.Buffer
	l := &logger.Logger{Logger: zerolog.New(&buf)}
	h := RequestID(logger.Middleware(l)(LoggingMiddleware()(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {}))))
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/v1/lists", nil))
	id := rec.Header().Get("X-Request-ID")
	if id == "" || !strings.Contains(buf.String(), `"request_id":"`+id+`"`) || strings.Contains(buf.String(), `"request_id":"-"`) || strings.Contains(buf.String(), `"request_id":""`) {
		t.Fatalf("log line lacks the request id %q: %s", id, buf.String())
	}
}

// The access line adds the outcome to the request logger's fields, so each
// field appears once and JSON readers do not see duplicate keys.
func TestLoggingMiddleware_WritesEachFieldOnce(t *testing.T) {
	var buf bytes.Buffer
	l := &logger.Logger{Logger: zerolog.New(&buf)}
	h := RequestID(logger.Middleware(l)(LoggingMiddleware()(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusNotFound)
	}))))
	h.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(http.MethodGet, "/api/v1/lists", nil))
	line := buf.String()
	for _, field := range []string{"request_id", "method", "path", "status", "duration", "user_id"} {
		if n := strings.Count(line, `"`+field+`":`); n != 1 {
			t.Errorf("%s appears %d times in %s", field, n, line)
		}
	}
	for _, want := range []string{`"level":"warn"`, `"method":"GET"`, `"path":"/api/v1/lists"`, `"status":404`, `"user_id":"anonymous"`} {
		if !strings.Contains(line, want) {
			t.Errorf("log line lacks %s: %s", want, line)
		}
	}
}

// Auth runs inside the access log and signs the request in on a derived
// context; the access line still names who made the request.
func TestLoggingMiddleware_NamesTheUserAuthSignedIn(t *testing.T) {
	var buf bytes.Buffer
	l := &logger.Logger{Logger: zerolog.New(&buf)}
	signIn := func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			next.ServeHTTP(w, r.WithContext(WithUserID(r.Context(), "4b3f0c9e-user")))
		})
	}
	h := RequestID(logger.Middleware(l)(LoggingMiddleware()(signIn(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusBadRequest)
	})))))
	h.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(http.MethodPatch, "/api/v1/groups/x", nil))
	if line := buf.String(); !strings.Contains(line, `"user_id":"4b3f0c9e-user"`) {
		t.Fatalf("log line does not name the signed-in user: %s", line)
	}
}
