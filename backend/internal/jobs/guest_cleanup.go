package jobs

import (
	"context"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// GuestCleanup locks inactive guests first, then retires guests that have
// remained locked through the recovery grace period. The user row is kept as
// an anonymized tombstone so shared-household foreign keys remain valid.
//
// Nobody is handed a role either: a household has none (D-82), and a guest
// nobody has seen for a week can be removed by anyone living there.
//
// Never a household, nor anything in one: a retired guest's lists, items,
// expenses, chores, notes and recipes stay for the people who live there
// (repositories.AnonymizeAccounts deletes only what was the guest's alone).
// A household nobody but retired guests ever used is AbandonedHouseholds'
// to delete, later.
type GuestCleanup struct {
	db  repositories.DBTX
	log *logger.Logger
	// hub tells the households a retired guest leaves; nil publishes nothing.
	hub *sse.Hub
}

func NewGuestCleanup(db repositories.DBTX, log *logger.Logger) *GuestCleanup {
	return &GuestCleanup{db: db, log: log}
}

// SetHub lets the job tell households that a retired guest left them.
func (j *GuestCleanup) SetHub(h *sse.Hub) { j.hub = h }

func (j *GuestCleanup) Run() {
	if j.db == nil {
		return
	}
	ctx, cancel := jobContext()
	defer cancel()
	tag, err := j.db.Exec(ctx, `
		UPDATE users
		SET is_active = FALSE, guest_locked_at = NOW(), auth_valid_after = NOW(), updated_at = NOW()
		WHERE is_guest AND is_active AND deleted_at IS NULL
		  AND COALESCE(guest_last_seen_at, created_at) < NOW() - INTERVAL '30 days'
	`)
	if err != nil {
		j.log.WithError(err).Error().Msg("lock inactive guests failed")
		return
	}
	if tag.RowsAffected() > 0 {
		j.log.Info().Int64("guests", tag.RowsAffected()).Msg("inactive guests locked")
	}

	// A few at a time: what one night does not finish the next one goes on
	// with, and a guest coming back does not wait for all the others.
	total := 0
	for ctx.Err() == nil {
		retired, err := j.retire(ctx, retireBatch)
		if err != nil {
			j.log.WithError(err).Error().Msg("retire expired guests failed")
			break
		}
		total += retired
		if retired < retireBatch {
			break
		}
	}
	if total > 0 {
		j.log.Info().Int("guests", total).Msg("locked guests retired")
	}
}

const retireBatch = 50

// retire anonymizes up to limit guests locked long enough, in one
// transaction, and returns how many.
//
// Locked guests retain their identity and data long enough for a valid
// guest refresh session to bring them back. Cleanup is deliberately based
// on guest_locked_at, not created_at, so active guests are never retired.
func (j *GuestCleanup) retire(ctx context.Context, limit int) (int, error) {
	tx, err := j.db.Begin(ctx)
	if err != nil {
		return 0, err
	}
	defer tx.Rollback(ctx) //nolint:errcheck // rollback after commit is a no-op
	rows, err := tx.Query(ctx, `
		SELECT id FROM users
		WHERE is_guest AND NOT is_active AND deleted_at IS NULL
		  -- One switched off by hand (internal/people) has no lock date; they go
		  -- when they would have gone anyway.
		  AND (guest_locked_at <= NOW() - INTERVAL '180 days'
		    OR (guest_locked_at IS NULL AND COALESCE(guest_last_seen_at, created_at) < NOW() - INTERVAL '210 days'))
		ORDER BY guest_locked_at LIMIT $1
		FOR UPDATE
	`, limit)
	if err != nil {
		return 0, err
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	if err != nil || len(ids) == 0 {
		return 0, err
	}
	now := time.Now().UTC()
	_, left, err := repositories.AnonymizeAccounts(ctx, tx, ids, now)
	if err != nil {
		return 0, err
	}
	// Marked, as an anonymized account otherwise looks like a deleted one:
	// AbandonedHouseholds reads it.
	if _, err := tx.Exec(ctx, `UPDATE users SET guest_retired_at = $1 WHERE id = ANY($2)`, now, ids); err != nil {
		return 0, err
	}
	if err := tx.Commit(ctx); err != nil {
		return 0, err
	}
	services.PublishMembersLeft(j.hub, left)
	return len(ids), nil
}
