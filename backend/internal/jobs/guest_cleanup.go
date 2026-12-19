package jobs

import (
	"context"
	"time"

	"github.com/google/uuid"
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
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	tx, err := j.db.Begin(ctx)
	if err != nil {
		j.log.WithError(err).Error().Msg("begin guest cleanup failed")
		return
	}
	defer tx.Rollback(ctx)
	rows, err := tx.Query(ctx, `
		SELECT id FROM users
		WHERE is_guest AND is_active AND deleted_at IS NULL
		  AND COALESCE(guest_last_seen_at, created_at) < NOW() - INTERVAL '30 days'
		FOR UPDATE
	`)
	if err != nil {
		j.log.WithError(err).Error().Msg("list expired guests failed")
		return
	}
	var ids []uuid.UUID
	for rows.Next() {
		var id uuid.UUID
		if err := rows.Scan(&id); err != nil {
			rows.Close()
			j.log.WithError(err).Error().Msg("scan expired guest failed")
			return
		}
		ids = append(ids, id)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		j.log.WithError(err).Error().Msg("read expired guests failed")
		return
	}
	if len(ids) > 0 {
		_, err = tx.Exec(ctx, `
			UPDATE users
			SET is_active = FALSE, guest_locked_at = NOW(), auth_valid_after = NOW(), updated_at = NOW()
			WHERE id = ANY($1)
		`, ids)
		if err != nil {
			j.log.WithError(err).Error().Msg("lock inactive guests failed")
			return
		}
	}

	// Locked guests retain their identity and data long enough for a valid
	// guest refresh session to bring them back. Cleanup is deliberately based
	// on guest_locked_at, not created_at, so active guests are never retired.
	rows, err = tx.Query(ctx, `
		SELECT id FROM users
		WHERE is_guest AND NOT is_active AND deleted_at IS NULL
		  AND guest_locked_at <= NOW() - INTERVAL '180 days'
		FOR UPDATE
	`)
	if err != nil {
		j.log.WithError(err).Error().Msg("list locked guests failed")
		return
	}
	var retiredIDs []uuid.UUID
	for rows.Next() {
		var id uuid.UUID
		if err := rows.Scan(&id); err != nil {
			rows.Close()
			j.log.WithError(err).Error().Msg("scan locked guest failed")
			return
		}
		retiredIDs = append(retiredIDs, id)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		j.log.WithError(err).Error().Msg("read locked guests failed")
		return
	}
	if len(retiredIDs) == 0 {
		if err := tx.Commit(ctx); err != nil {
			j.log.WithError(err).Error().Msg("commit guest locks failed")
		}
		if len(ids) > 0 {
			j.log.Info().Int("guests", len(ids)).Msg("inactive guests locked")
		}
		return
	}
	now := time.Now().UTC()
	_, left, err := repositories.AnonymizeAccounts(ctx, tx, retiredIDs, now)
	if err != nil {
		j.log.WithError(err).Error().Msg("retire expired guests failed")
		return
	}
	// Marked, as an anonymized account otherwise looks like a deleted one:
	// AbandonedHouseholds reads it.
	if _, err := tx.Exec(ctx, `UPDATE users SET guest_retired_at = $1 WHERE id = ANY($2)`, now, retiredIDs); err != nil {
		j.log.WithError(err).Error().Msg("mark retired guests failed")
		return
	}
	if err := tx.Commit(ctx); err != nil {
		j.log.WithError(err).Error().Msg("commit guest cleanup failed")
		return
	}
	services.PublishMembersLeft(j.hub, left)
	j.log.Info().Int("guests", len(retiredIDs)).Msg("locked guests retired")
}
