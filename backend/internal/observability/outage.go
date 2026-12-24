package observability

import (
	"errors"
	"fmt"
	"net/http"
	"sync/atomic"
	"time"

	"github.com/getsentry/sentry-go"

	"github.com/mitlist-app/mitlist/internal/watch"
)

// arriving is false while the last report handed to the error tracker did
// not get there.
var arriving atomic.Bool

// deliveries notes how handing reports over goes. The SDK drops a refused
// report without a word, so a wrong DSN looked just like a quiet week.
type deliveries struct{ next http.RoundTripper }

func (d deliveries) RoundTrip(r *http.Request) (*http.Response, error) {
	resp, err := d.next.RoundTrip(r)
	news := err
	if err == nil && resp.StatusCode >= http.StatusBadRequest {
		news = watch.As(watch.HTTPKind(resp.StatusCode), errors.New(resp.Status))
	}
	arriving.Store(news == nil)
	watch.Note(watch.ErrorReports, news)
	return resp, err
}

// ReportOutage sends one report when something stops working and one when it
// works again, and says whether it arrived: one that did not is owed until
// it does. Both have the same fingerprint, so an outage is one issue.
func ReportOutage(o watch.Outage) bool {
	if sentry.CurrentHub().Client() == nil {
		return true // nobody to send it to: the log has it
	}
	event := sentry.NewEvent()
	event.Logger = "watch"
	event.Fingerprint = []string{"outage", string(o.Service)}
	event.Tags = map[string]string{"service": string(o.Service), "kind": string(o.Kind)}
	what := OutageLine(o)
	if o.ClosedAt == nil {
		event.Level = sentry.LevelError
		if o.Service.Minor() {
			event.Level = sentry.LevelWarning
		}
		event.Exception = []sentry.Exception{{Type: "Outage", Value: what}}
	} else {
		event.Level = sentry.LevelInfo
		event.Message = what
	}
	arriving.Store(true)
	sentry.CaptureEvent(event)
	return sentry.Flush(10*time.Second) && arriving.Load()
}

// OutageLine puts an outage into words.
func OutageLine(o watch.Outage) string {
	const at = "2006-01-02 15:04 UTC"
	if o.ClosedAt == nil {
		return fmt.Sprintf("not working since %s: %s (%s)", o.OpenedAt.UTC().Format(at), o.Service.Title(), o.Kind.Why())
	}
	return fmt.Sprintf("working again: %s. It was down from %s to %s (%s)", o.Service.Title(),
		o.OpenedAt.UTC().Format(at), o.ClosedAt.UTC().Format(at), o.Kind.Why())
}
