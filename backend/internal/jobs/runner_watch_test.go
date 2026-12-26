package jobs

import (
	"errors"
	"io"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/onboarding"
	mailservice "github.com/mitlist-app/mitlist/internal/services/mail"
	"github.com/mitlist-app/mitlist/internal/watch"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// Most jobs log what went wrong and return: such a run counts as failed, or
// a job that has done nothing for weeks looks as well as one that works.
func TestRunner_AJobThatLogsErrorsIsDown(t *testing.T) {
	log := &logger.Logger{Logger: zerolog.New(io.Discard).Level(zerolog.WarnLevel)}
	r := NewRunner(nil, nil, log)
	broken, warns := true, func() {}
	own := r.Log("watched-job")
	run := r.wrapJob("watched-job", "* * * * *", func() {
		own.WithField("table", "x").Warn().Msg("one row was odd")
		if broken {
			own.WithField("table", "x").Error().Msg("cannot read the queue")
		}
		warns()
	})
	job := watch.Job("watched-job")
	run()
	assert.False(t, watch.Down(job), "once is no outage")
	run()
	assert.True(t, watch.Down(job))
	broken = false
	run()
	assert.False(t, watch.Down(job), "a warning is no failure")
	broken, warns = false, func() { panic("boom") }
	run()
	run()
	assert.True(t, watch.Down(job), "a panic is one")
}

// A job whose turns pass without it is missed, by the time that passed.
func TestRunner_MissesAJobThatDoesNotRun(t *testing.T) {
	r := NewRunner(nil, nil, &logger.Logger{Logger: zerolog.New(io.Discard)})
	r.register("hourly", "0 * * * *", func() {}, true)
	r.register("nightly", "0 3 * * *", func() {}, true)
	r.register("off", "0 3 * * *", func() {}, false)
	now := time.Now()
	require.Empty(t, r.missing(now.Add(2*time.Hour)))
	assert.Equal(t, []string{"hourly"}, r.missing(now.Add(3*time.Hour)))
	assert.Len(t, r.missing(now.Add(49*time.Hour)), 2)
	r.ended("hourly", true)
	assert.Empty(t, r.missing(now.Add(time.Hour)))
}

type deadMailer struct{ tries int }

func (d *deadMailer) SendHTMLWithHeadersOnce(string, string, string, string, []mailservice.Header) error {
	d.tries++
	return errors.New("403 the key no longer works")
}

// Campaign mail stops when email does: a step is claimed before it is sent,
// so each one tried in an outage is a mail that person never gets.
func TestCampaigns_StopWhenEmailDoes(t *testing.T) {
	now := time.Date(2027, time.March, 1, 12, 0, 0, 0, time.UTC)
	repo := &fakeOnboardingRepo{ledger: map[uuid.UUID]map[string]onboardingLedgerEntry{}}
	for range 20 {
		repo.candidates = append(repo.candidates, onboardingCandidate{ID: uuid.New(), Email: "a@example.com", CreatedAt: now.Add(-onboarding.Steps[0].After - time.Hour)})
	}
	mail := &deadMailer{}
	job := newOnboardingTips(repo, mail, &logger.Logger{Logger: zerolog.New(io.Discard)})
	job.now = func() time.Time { return now }
	_, failed := job.run(t.Context())
	assert.Equal(t, maxFailedInARow, failed)
	assert.Equal(t, maxFailedInARow, mail.tries)
}
