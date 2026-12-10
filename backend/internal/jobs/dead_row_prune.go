package jobs

import (
	"context"
	"time"

	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// deadRows names, per table, the rows no reader can use any more.
var deadRows = []struct{ table, where string }{
	// A handoff code is exchanged only before it expires.
	{"oauth_handoffs", "expires_at < NOW() - INTERVAL '1 day'"},
	// A revocation is checked only while the token it names lives;
	// expires_at is that token's expiry.
	{"auth_access_revocations", "expires_at < NOW() - INTERVAL '1 day'"},
	// A reset link is consumed only before it expires, used or not.
	{"password_reset_tokens", "expires_at < NOW() - INTERVAL '1 day'"},
	// A window past its length restarts at one attempt, as a missing row
	// does; the longest window is 30 days (a guest install's quota).
	{"auth_login_limits", "window_started_at < NOW() - INTERVAL '31 days'"},
	// An expired key is claimed afresh by the next request that sends it.
	{"request_idempotency", "expires_at < NOW()"},
}

// DeadRowPrune deletes rows that expired and that nothing reads any more.
type DeadRowPrune struct {
	db  repositories.DBTX
	log *logger.Logger
}

func NewDeadRowPrune(db repositories.DBTX, log *logger.Logger) *DeadRowPrune {
	return &DeadRowPrune{db: db, log: log}
}

func (j *DeadRowPrune) Run() {
	if j.db == nil {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	for _, dead := range deadRows {
		tag, err := j.db.Exec(ctx, "DELETE FROM "+dead.table+" WHERE "+dead.where)
		if err != nil {
			j.log.WithField("table", dead.table).WithError(err).Error().Msg("prune dead rows failed")
			continue
		}
		if n := tag.RowsAffected(); n > 0 {
			j.log.Info().Str("table", dead.table).Int64("rows", n).Msg("dead rows pruned")
		}
	}
}
