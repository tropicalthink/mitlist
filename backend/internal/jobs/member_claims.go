package jobs

import (
	"context"
	"time"

	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// MemberClaims settles "That was me" claims (plans/071, D-83) every ten
// minutes: a claim whose guest has used the app since ends, one nobody
// answered in 14 days lapses, and in a household of only the claimer and the
// guest a claim a day old with no sign of the guest completes.
type MemberClaims struct {
	db      repositories.DBTX
	service *services.MemberClaimService
	log     *logger.Logger
}

// NewMemberClaims creates the job.
func NewMemberClaims(db repositories.DBTX, hub *sse.Hub, log *logger.Logger) *MemberClaims {
	groups := repositories.NewGroupRepository(db)
	svc := services.NewMemberClaimService(repositories.NewMemberClaimRepository(db),
		repositories.NewFinanceRepo(db), groups)
	svc.SetHub(hub)
	// A merge takes the guest out of the chore rotations here too.
	svc.SetMemberOrderSyncer(services.NewChoreService(
		repositories.NewChoreRepository(db), groups, repositories.NewListRepository(db)))
	return &MemberClaims{db: db, service: svc, log: log}
}

// Run runs the job now.
func (j *MemberClaims) Run() {
	if j.db == nil {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	merged, err := j.service.SettleDue(ctx)
	if err != nil {
		j.log.WithError(err).Error().Msg("settling member claims failed")
		return
	}
	if merged > 0 {
		j.log.Info().Int("merged", merged).Msg("member claims completed")
	}
}
