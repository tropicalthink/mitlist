package jobs

import (
	"context"
	"sync"
	"testing"
	"time"

	"github.com/getsentry/sentry-go"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/pkg/logger"
)

// sentryRecorder is a sentry.Transport that keeps what the jobs sent.
type sentryRecorder struct {
	mu       sync.Mutex
	checkIns []string
	errors   []*sentry.Event
}

func (s *sentryRecorder) Configure(sentry.ClientOptions) {}
func (s *sentryRecorder) SendEvent(e *sentry.Event) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if e.CheckIn != nil {
		s.checkIns = append(s.checkIns, e.CheckIn.MonitorSlug+":"+string(e.CheckIn.Status))
		return
	}
	s.errors = append(s.errors, e)
}
func (s *sentryRecorder) Flush(time.Duration) bool              { return true }
func (s *sentryRecorder) FlushWithContext(context.Context) bool { return true }
func (s *sentryRecorder) Close()                                {}

func monitoredRunner(t *testing.T) (*Runner, *sentryRecorder) {
	t.Helper()
	rec := &sentryRecorder{}
	require.NoError(t, sentry.Init(sentry.ClientOptions{Dsn: "https://test@example.com/1", Transport: rec}))
	t.Cleanup(func() { sentry.CurrentHub().BindClient(nil) })
	r := NewRunner(nil, nil, logger.New("test"))
	r.EnableSentryMonitoring(true)
	return r, rec
}

// Jobs that run every minute send no check-ins; slower ones open and close one.
func TestRunner_ChecksInOnlyJobsSlowerThanEveryMinute(t *testing.T) {
	r, rec := monitoredRunner(t)

	for i := 0; i < 3; i++ {
		r.wrapJob("pinwall-reminder", "* * * * *", func() {})()
	}
	r.wrapJob("attachment-cleanup", "*/15 * * * *", func() {})()
	r.wrapJob("chore-scheduler", "1 0 * * *", func() {})()

	rec.mu.Lock()
	defer rec.mu.Unlock()
	assert.Equal(t, []string{
		"attachment-cleanup:" + string(sentry.CheckInStatusInProgress),
		"attachment-cleanup:" + string(sentry.CheckInStatusOK),
		"chore-scheduler:" + string(sentry.CheckInStatusInProgress),
		"chore-scheduler:" + string(sentry.CheckInStatusOK),
	}, rec.checkIns)
}

// An every-minute job that panics is still reported, tagged with its name.
func TestRunner_EveryMinuteJobPanicIsReported(t *testing.T) {
	r, rec := monitoredRunner(t)

	r.wrapJob("list-reminder", "* * * * *", func() { panic("boom") })()

	rec.mu.Lock()
	defer rec.mu.Unlock()
	assert.Empty(t, rec.checkIns)
	require.Len(t, rec.errors, 1)
	assert.Equal(t, "list-reminder", rec.errors[0].Tags["job"])
}
