package jobs

import (
	"context"
	"time"

	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// deadRows names, per table, the rows no reader can use any more or that
// are past their retention period.
var deadRows = []struct{ table, where string }{
	// A handoff code is exchanged only before it expires.
	{"oauth_handoffs", "expires_at < NOW() - INTERVAL '1 day'"},
	// A revocation is checked only while the token it names lives;
	// expires_at is that token's expiry.
	{"auth_access_revocations", "expires_at < NOW() - INTERVAL '1 day'"},
	// A reset link is consumed only before it expires, used or not.
	{"password_reset_tokens", "expires_at < NOW() - INTERVAL '1 day'"},
	// So is a sign-up's code; its row holds an address and a password hash.
	// The day leaves room for a letter still waiting to renew it.
	{"email_verification_tokens", "expires_at < NOW() - INTERVAL '1 day'"},
	// A letter ended long ago says nothing any more (services/letters.go).
	{"letters", "done_at < NOW() - INTERVAL '14 days'"},
	// The hourly counts and the ended outages of the watch (internal/watch).
	{"gate_counts", "hour < NOW() - INTERVAL '60 days'"},
	{"outages", "closed_at < NOW() - INTERVAL '12 months'"},
	// A window past its length restarts at one attempt, as a missing row
	// does; the longest window is 30 days (a guest install's quota).
	{"auth_login_limits", "window_started_at < NOW() - INTERVAL '31 days'"},
	// An expired key is claimed afresh by the next request that sends it.
	{"request_idempotency", "expires_at < NOW()"},
	// A session is kept 90 days after it ended (D-34). Until a revoked
	// session expires, presenting its token revokes the whole family; past
	// 90 days a missing row still refuses the token, only without that
	// revocation.
	{"auth_sessions", "expires_at < NOW() - INTERVAL '90 days' OR revoked_at < NOW() - INTERVAL '90 days'"},
	// The back office's one-time numbers, and who looked at whom after a year.
	{"people_nonces", "expires_at < NOW()"},
	{"people_log", "at < NOW() - INTERVAL '12 months'"},
	// A read notification is kept 12 months after it was read; unread ones
	// stay (D-34).
	{"notifications", "is_read AND read_at < NOW() - INTERVAL '12 months'"},
}

// deadRowBatch bounds one DELETE, so a backlog goes in short statements
// that never hold many row locks at once.
const deadRowBatch = 5000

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
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Minute)
	defer cancel()
	for _, dead := range deadRows {
		n, err := j.prune(ctx, dead.table, dead.where)
		if err != nil {
			j.log.WithField("table", dead.table).WithError(err).Error().Int64("rows", n).Msg("prune dead rows failed")
			continue
		}
		if n > 0 {
			j.log.Info().Str("table", dead.table).Int64("rows", n).Msg("dead rows pruned")
		}
	}
}

func (j *DeadRowPrune) prune(ctx context.Context, table, where string) (int64, error) {
	var total int64
	for {
		tag, err := j.db.Exec(ctx, "DELETE FROM "+table+" WHERE ctid = ANY(ARRAY(SELECT ctid FROM "+table+" WHERE "+where+" LIMIT $1))", deadRowBatch)
		if err != nil {
			return total, err
		}
		total += tag.RowsAffected()
		if tag.RowsAffected() < deadRowBatch {
			return total, nil
		}
	}
}
