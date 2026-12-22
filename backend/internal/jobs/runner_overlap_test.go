package jobs

import (
	"sync/atomic"
	"testing"
	"time"

	"github.com/mitlist-app/mitlist/pkg/logger"
	"github.com/robfig/cron/v3"
	"github.com/stretchr/testify/require"
)

// A slow database makes a job outlast its interval. The next tick passes;
// it used to crash the server.
func TestSlowJobSkipsTheNextTick(t *testing.T) {
	c := newCron(logger.New("test"))
	var runs atomic.Int32
	release := make(chan struct{})
	id := c.Schedule(cron.Every(time.Hour), cron.FuncJob(func() {
		runs.Add(1)
		<-release
	}))
	job := c.Entry(id).WrappedJob

	done := make(chan struct{})
	go func() { job.Run(); close(done) }()
	require.Eventually(t, func() bool { return runs.Load() == 1 }, time.Second, time.Millisecond)

	require.NotPanics(t, job.Run)
	require.Equal(t, int32(1), runs.Load())

	close(release)
	<-done
	job.Run()
	require.Equal(t, int32(2), runs.Load())
}

func TestPanickingJobDoesNotEscape(t *testing.T) {
	c := newCron(logger.New("test"))
	id := c.Schedule(cron.Every(time.Hour), cron.FuncJob(func() { panic("boom") }))
	require.NotPanics(t, c.Entry(id).WrappedJob.Run)
}
