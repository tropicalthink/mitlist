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
// Never a household, nor anything in one: a retired guest's lists, items,
// expenses, chores, notes and recipes stay for the people who live there
// (repositories.AnonymizeAccounts deletes only what was the guest's alone),
// and a household nobody else used stays too, as account deletion leaves it.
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
		// A household its other members still use keeps someone to run
		// it: where every admin is now locked (a guest who started the
		// household and stopped coming, D-79), its longest-standing active
		// member becomes an admin too. The guest keeps their role, and
		// everything they added stays.
		_, err = tx.Exec(ctx, `
			UPDATE group_memberships gm SET role = 'admin'
			FROM (
				SELECT DISTINCT ON (m.group_id) m.id, m.group_id
				FROM group_memberships m
				JOIN users u ON u.id = m.user_id
				WHERE m.left_at IS NULL AND u.is_active AND u.deleted_at IS NULL
				  AND m.group_id IN (
					SELECT group_id FROM group_memberships
					WHERE user_id = ANY($1) AND left_at IS NULL
				  )
				ORDER BY m.group_id, m.joined_at, m.user_id
			) heir
			WHERE gm.id = heir.id
			  AND NOT EXISTS (
				SELECT 1 FROM group_memberships a
				JOIN users au ON au.id = a.user_id
				WHERE a.group_id = heir.group_id AND a.left_at IS NULL AND a.role = 'admin'
				  AND au.is_active AND au.deleted_at IS NULL
			  )
		`, ids)
		if err != nil {
			j.log.WithError(err).Error().Msg("hand households of locked guests to an active member failed")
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
	_, left, err := repositories.AnonymizeAccounts(ctx, tx, retiredIDs, time.Now().UTC())
	if err != nil {
		j.log.WithError(err).Error().Msg("retire expired guests failed")
		return
	}
	if err := tx.Commit(ctx); err != nil {
		j.log.WithError(err).Error().Msg("commit guest cleanup failed")
		return
	}
	services.PublishMembersLeft(j.hub, left)
	j.log.Info().Int("guests", len(retiredIDs)).Msg("locked guests retired")
}
