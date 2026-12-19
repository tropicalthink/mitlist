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

	assert.Len(t, r.jobs, 12)

	expected := map[string]struct {
		schedule string
		enabled  bool
	}{
		"chore-scheduler":      {"1 0 * * *", true},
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

	assert.Len(t, r.jobs, 13)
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
