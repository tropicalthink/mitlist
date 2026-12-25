package observability

import (
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/getsentry/sentry-go"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/watch"
)

// A report of an outage counts as sent only when the tracker took it: one
// that did not arrive is told again, and that nothing arrives is noticed.
func TestReportOutageSaysWhetherItArrived(t *testing.T) {
	var mu sync.Mutex
	status := http.StatusForbidden
	var got []string
	tracker := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		mu.Lock()
		defer mu.Unlock()
		got = append(got, string(body))
		w.WriteHeader(status)
	}))
	defer tracker.Close()
	_, on, err := Init(&config.Config{SentryDSN: strings.Replace(tracker.URL, "://", "://key@", 1) + "/1", Environment: "test"}, "test")
	if err != nil || !on {
		t.Fatalf("on %v, %v", on, err)
	}
	defer sentry.CurrentHub().BindClient(nil)

	o := watch.Outage{Service: watch.MailSES, Kind: watch.Credentials, OpenedAt: time.Date(2026, 11, 10, 16, 20, 0, 0, time.UTC)}
	if ReportOutage(o) {
		t.Fatal("a report the tracker refused counts as sent")
	}
	mu.Lock()
	status = http.StatusOK
	got = nil
	mu.Unlock()
	if !ReportOutage(o) {
		t.Fatal("a report the tracker took counts as not sent")
	}
	mu.Lock()
	defer mu.Unlock()
	if len(got) != 1 || !strings.Contains(got[0], "not working since 2026-11-10 16:20 UTC: email through Amazon SES (our key, secret or password is not accepted)") {
		t.Fatalf("sent %v", got)
	}
}

func TestReportOutageWithoutATracker(t *testing.T) {
	sentry.CurrentHub().BindClient(nil)
	if !ReportOutage(watch.Outage{Service: watch.MailSES, Kind: watch.Credentials}) {
		t.Fatal("without a tracker there is nothing to try again")
	}
}
