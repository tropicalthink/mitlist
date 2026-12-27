package jobs

import (
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// ChoreDays brings the chores in line with the day in each household's zone,
// every quarter of an hour: the week of a cleaning plan that is over is closed
// and the next opened (plans/076), and bins that were collected make room for
// the next time. A read that comes before it does the same for its household.
type ChoreDays struct {
	service *services.ChoreService
	log     *logger.Logger
}

// NewChoreDays creates the job.
func NewChoreDays(db repositories.DBTX, hub *sse.Hub, log *logger.Logger) *ChoreDays {
	if db == nil {
		return &ChoreDays{log: log}
	}
	svc := services.NewChoreService(repositories.NewChoreRepository(db), repositories.NewGroupRepository(db), repositories.NewListRepository(db))
	svc.SetHub(hub)
	return &ChoreDays{service: svc, log: log}
}

// Run runs the job now.
func (j *ChoreDays) Run() {
	if j.service == nil {
		return
	}
	ctx, cancel := jobContext()
	defer cancel()
	weeks, passed, err := j.service.TurnDays(ctx)
	if err != nil {
		j.log.WithError(err).Error().Msg("turning the chores to today failed for some households")
	}
	if weeks+passed > 0 {
		j.log.Info().Int("weeks", weeks).Int("passed", passed).Msg("chores turned to today")
	}
}
