package repositories

import (
	"context"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/mitlist-app/mitlist/internal/trip"
)

// DBTX is a minimal interface for pgx pool operations used by repositories.
// It is satisfied by both *pgxpool.Pool and pgxmock.PgxPoolIface.
type DBTX interface {
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
	Begin(ctx context.Context) (pgx.Tx, error)
}

// livesThere is whether a membership (group_memberships gm) is one: not of
// someone who has left.
const livesThere = `gm.left_at IS NULL AND gm.role IN ('admin', 'member')`

// atOnce runs reads that do not need each other, together where db lets them
// travel together and one after another on a transaction.
func atOnce(ctx context.Context, db DBTX, reads ...func(context.Context) error) error {
	switch db := db.(type) {
	case *trip.DB:
		return trip.Together(ctx, reads...)
	case pgx.Tx:
		return trip.TogetherIn(ctx, db, reads...)
	}
	for _, read := range reads {
		if err := read(ctx); err != nil {
			return err
		}
	}
	return nil
}

// later writes what nothing is read back from: within a transaction it goes
// out with the next statement or the commit, which then say if it failed.
func later(ctx context.Context, db DBTX, sql string, args ...any) error {
	if tx, ok := db.(pgx.Tx); ok {
		return trip.Later(ctx, tx, sql, args...)
	}
	_, err := db.Exec(ctx, sql, args...)
	return err
}
