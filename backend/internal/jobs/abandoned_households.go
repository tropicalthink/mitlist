package jobs

import (
	"context"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// AbandonedHouseholdMode is what the abandoned household cleanup does
// (ABANDONED_HOUSEHOLD_CLEANUP): nothing, only log what it would delete, or
// delete.
type AbandonedHouseholdMode string

const (
	AbandonedHouseholdsOff    AbandonedHouseholdMode = "off"
	AbandonedHouseholdsDryRun AbandonedHouseholdMode = "dry_run"
	AbandonedHouseholdsDelete AbandonedHouseholdMode = "delete"
)

// ParseAbandonedHouseholdMode reads the setting; anything else is a dry run.
func ParseAbandonedHouseholdMode(s string) AbandonedHouseholdMode {
	switch m := AbandonedHouseholdMode(s); m {
	case AbandonedHouseholdsOff, AbandonedHouseholdsDelete:
		return m
	}
	return AbandonedHouseholdsDryRun
}

// abandonedAfterRetired is how long the last guest of a household must have
// been retired before the household goes. Retirement itself comes 30 days
// after a guest was last seen plus 180 days locked (GuestCleanup), so a
// household goes no sooner than about eight months after anyone used it.
const abandonedAfterRetired = 30 * 24 * time.Hour

// abandonedBatch is how many households one run deletes at most.
const abandonedBatch = 200

// abandonedWhere is true of a household g nobody can use any more: it has
// members, and every member it ever had (memberships that ended too) is a
// guest GuestCleanup retired at least abandonedAfterRetired ago, so nobody
// can sign in to it again; a retired guest cannot come back. A real account,
// a deleted one, a guest who can still come back, or someone retired too
// recently keeps it, as does money that names anyone else (a payer, a split
// or a payment), and a subscription pinned to it. $1 is the retirement
// cut-off.
const abandonedWhere = `
	EXISTS (SELECT 1 FROM group_memberships m WHERE m.group_id = g.id)
	AND NOT EXISTS (
		SELECT 1 FROM group_memberships m JOIN users u ON u.id = m.user_id
		WHERE m.group_id = g.id AND (u.guest_retired_at IS NULL OR u.guest_retired_at > $1))
	AND NOT EXISTS (
		SELECT 1 FROM expenses e JOIN users u ON u.id = e.payer_id
		WHERE e.group_id = g.id AND u.guest_retired_at IS NULL)
	AND NOT EXISTS (
		SELECT 1 FROM expenses e JOIN splits s ON s.expense_id = e.id JOIN users u ON u.id = s.user_id
		WHERE e.group_id = g.id AND u.guest_retired_at IS NULL)
	AND NOT EXISTS (
		SELECT 1 FROM settlements s JOIN users u ON u.id IN (s.from_user_id, s.to_user_id)
		WHERE s.group_id = g.id AND u.guest_retired_at IS NULL)
	AND NOT EXISTS (SELECT 1 FROM billing_subscriptions b WHERE b.primary_group_id = g.id)`

// AbandonedHouseholds deletes households only retired guests ever lived in
// (see abandonedWhere), the way their last member deleting one would
// (repositories.DeleteGroupWith); their stored files are queued in
// stored_file_deletions for the attachment sweeper. Daily; in dry-run mode
// (the default) it only logs the households it would delete.
type AbandonedHouseholds struct {
	db   repositories.DBTX
	log  *logger.Logger
	mode AbandonedHouseholdMode
	now  func() time.Time
}

func NewAbandonedHouseholds(db repositories.DBTX, mode AbandonedHouseholdMode, log *logger.Logger) *AbandonedHouseholds {
	return &AbandonedHouseholds{db: db, log: log, mode: mode, now: time.Now}
}

// Candidates lists the households a run would delete, oldest ids first.
func (j *AbandonedHouseholds) Candidates(ctx context.Context) ([]uuid.UUID, error) {
	cutoff := j.now().Add(-abandonedAfterRetired)
	rows, err := j.db.Query(ctx, `
		SELECT g.id FROM groups g
		WHERE g.id IN (
			SELECT m.group_id FROM group_memberships m JOIN users u ON u.id = m.user_id
			WHERE u.guest_retired_at <= $1)
		AND `+abandonedWhere+`
		ORDER BY g.id
		LIMIT $2`, cutoff, abandonedBatch)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
}

func (j *AbandonedHouseholds) Run() {
	if j.db == nil || j.mode == AbandonedHouseholdsOff {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Minute)
	defer cancel()
	ids, err := j.Candidates(ctx)
	if err != nil {
		j.log.WithError(err).Error().Msg("list abandoned households failed")
		return
	}
	if len(ids) == 0 {
		return
	}
	if j.mode != AbandonedHouseholdsDelete {
		j.log.Info().Int("households", len(ids)).Interface("group_ids", ids).
			Msg("abandoned households found (dry run: ABANDONED_HOUSEHOLD_CLEANUP=delete deletes them)")
		return
	}
	deleted := 0
	for _, id := range ids {
		gone, err := j.deleteOne(ctx, id)
		if err != nil {
			j.log.WithError(err).Error().Str("group_id", id.String()).Msg("delete abandoned household failed")
			continue
		}
		if gone {
			deleted++
		}
	}
	j.log.Info().Int("households", deleted).Msg("abandoned households deleted")
}

// deleteOne checks the household again under its lock, so a member who
// joined since the list was read keeps it, and deletes it in the same
// transaction. False when it no longer qualifies.
func (j *AbandonedHouseholds) deleteOne(ctx context.Context, id uuid.UUID) (bool, error) {
	tx, err := j.db.Begin(ctx)
	if err != nil {
		return false, err
	}
	defer tx.Rollback(ctx)
	// A join holds the household's row (its membership's key), so this
	// waits for one in flight, and the check below then sees it.
	if _, err := tx.Exec(ctx, `SELECT 1 FROM groups WHERE id = $1 FOR UPDATE`, id); err != nil {
		return false, err
	}
	var still bool
	if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM groups g WHERE g.id = $2 AND `+abandonedWhere+`)`,
		j.now().Add(-abandonedAfterRetired), id).Scan(&still); err != nil {
		return false, err
	}
	if !still {
		return false, nil
	}
	keys, err := repositories.DeleteGroupWith(ctx, tx, id)
	if err != nil {
		return false, err
	}
	if len(keys) > 0 {
		if _, err := tx.Exec(ctx, `
			INSERT INTO stored_file_deletions (object_key, delete_after)
			SELECT k, $2 FROM unnest($1::text[]) AS k
			WHERE k <> '' AND k <> 'pending'
			ON CONFLICT (object_key) DO NOTHING`, keys, j.now()); err != nil {
			return false, err
		}
	}
	if err := tx.Commit(ctx); err != nil {
		return false, err
	}
	return true, nil
}
