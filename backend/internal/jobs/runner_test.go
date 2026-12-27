package jobs

import (
	"testing"

	"github.com/mitlist-app/mitlist/pkg/logger"
	"github.com/stretchr/testify/assert"
)

func TestRunner_RegisterAll(t *testing.T) {
	log := logger.New("test")
	r := NewRunner(nil, nil, log)
	r.RegisterAll()

	assert.Len(t, r.jobs, 14)

	expected := map[string]struct {
		schedule string
		enabled  bool
	}{
		"chore-scheduler":      {"1 0 * * *", true},
		"chore-days":           {"*/15 * * * *", true},
		"recurring-expense":    {"0 * * * *", true},
		"chore-reminder":       {"0 * * * *", true},
		"weekly-summary":       {"0 * * * *", true},
		"pinwall-reminder":     {"* * * * *", true},
		"list-reminder":        {"* * * * *", true},
		"guest-cleanup":        {"15 3 * * *", true},
		"abandoned-households": {"30 3 * * *", true},
		"member-stays":         {"5 * * * *", true},
		"member-claims":        {"*/10 * * * *", true},
		"dead-row-prune":       {"40 3 * * *", true},
		"activation-report":    {"0 8 * * 1", true},
		"product-events-prune": {"10 4 * * *", true},
	}

	for _, j := range r.jobs {
		exp, ok := expected[j.Name]
		assert.True(t, ok, "unexpected job %s", j.Name)
		assert.Equal(t, exp.schedule, j.Schedule, "job %s schedule mismatch", j.Name)
		assert.Equal(t, exp.enabled, j.Enabled, "job %s enabled mismatch", j.Name)
	}
}

// Off, the abandoned household cleanup is registered but never runs.
func TestRunner_AbandonedHouseholdsOff(t *testing.T) {
	r := NewRunner(nil, nil, logger.New("test"))
	r.SetAbandonedHouseholdMode(AbandonedHouseholdsOff)
	r.RegisterAll()
	for _, j := range r.jobs {
		if j.Name == "abandoned-households" {
			assert.False(t, j.Enabled)
			return
		}
	}
	t.Fatal("abandoned-households not registered")
}

func TestParseAbandonedHouseholdMode(t *testing.T) {
	assert.Equal(t, AbandonedHouseholdsDelete, ParseAbandonedHouseholdMode("delete"))
	assert.Equal(t, AbandonedHouseholdsOff, ParseAbandonedHouseholdMode("off"))
	assert.Equal(t, AbandonedHouseholdsDryRun, ParseAbandonedHouseholdMode(""))
	assert.Equal(t, AbandonedHouseholdsDryRun, ParseAbandonedHouseholdMode("yes please"))
}

func TestRunner_RegisterAll_WithDispatcherRegistersListDigest(t *testing.T) {
	log := logger.New("test")
	r := NewRunnerWithDispatcher(nil, &capturedDispatch{}, log)
	r.RegisterAll()

	assert.Len(t, r.jobs, 15)
	found := false
	for _, job := range r.jobs {
		if job.Name == "list-notification-digest" {
			found = true
			assert.Equal(t, "* * * * *", job.Schedule)
			assert.True(t, job.Enabled)
		}
	}
	assert.True(t, found)
}

// A job still running when it is due again is skipped, and the server lives.
func TestRunner_SkipsAJobStillRunning(t *testing.T) {
	for name, r := range map[string]*Runner{
		"push":       NewRunner(nil, nil, logger.New("test")),
		"dispatcher": NewRunnerWithDispatcher(nil, nil, logger.New("test")),
	} {
		t.Run(name, func(t *testing.T) {
			started, release := make(chan struct{}), make(chan struct{})
			runs := 0
			r.register("slow", "* * * * *", func() {
				runs++
				close(started)
				<-release
			}, true)
			job := r.cron.Entries()[0].WrappedJob

			done := make(chan struct{})
			go func() { job.Run(); close(done) }()
			<-started
			assert.NotPanics(t, job.Run)
			close(release)
			<-done
			assert.Equal(t, 1, runs)
		})
	}
}
