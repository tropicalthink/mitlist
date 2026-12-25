package repositories

import (
	"context"

	"github.com/google/uuid"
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

// livesIn is whether user (a parameter) lives in group (a column).
func livesIn(user, group string) string {
	return `EXISTS (SELECT 1 FROM group_memberships gm WHERE gm.group_id = ` + group + ` AND gm.user_id = ` + user + ` AND ` + livesThere + `)`
}

// liveIn refuses unless everyone in people lives in groupID, for ahead.
func liveIn(groupID uuid.UUID, people ...uuid.UUID) trip.Statement {
	return trip.Check(trip.ErrWaits, `NOT EXISTS (SELECT 1 FROM unnest($2::uuid[]) AS person(id) WHERE NOT `+livesIn("person.id", "$1")+`)`, groupID, people)
}

// ahead saves a change in one round trip with every check it depends on:
// the request's own, and statements, which refuse what the caller may not do
// (trip.DB.Ahead). trip.ErrWaits says that nothing was saved and the service
// has to go the ordinary way, step by step, which also words the refusal.
//
// A request narrowed to some households (WithGroupScope) always goes that
// way: these statements know nothing of it.
func ahead(ctx context.Context, db DBTX, statements ...trip.Statement) error {
	d, travels := db.(*trip.DB)
	if _, narrowed := ctx.Value(groupScopeKey{}).([]uuid.UUID); narrowed || !travels || !trip.Travels(ctx) {
		return trip.ErrWaits
	}
	return d.Ahead(ctx, statements...)
}

// keeping remembers value, an SQL expression, for the statements that follow
// it in its transaction, which read it with kept: what one of them has to know
// of an earlier one does not have to come here and go back.
func keeping(name, value string, args ...any) trip.Statement {
	return trip.Statement{SQL: "SELECT set_config('mitlist." + name + "', (" + value + ")::text, true)", Args: args}
}

// kept is what keeping remembered, as an SQL expression of type as; NULL for
// nothing.
func kept(name, as string) string {
	return "NULLIF(current_setting('mitlist." + name + "', true), '')::" + as
}

// oneRow reads the one row an Exactly(1) statement answers with.
func oneRow(fields ...any) func(pgx.Rows) error {
	return func(rows pgx.Rows) error {
		_, err := pgx.CollectOneRow(rows, func(row pgx.CollectableRow) (struct{}, error) { return struct{}{}, row.Scan(fields...) })
		return err
	}
}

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

// hold begins a transaction with locks and what reads ask in its first round
// trip (trip.DB.Hold).
func hold(ctx context.Context, db DBTX, locks []trip.Statement, reads func(tx pgx.Tx) []func(context.Context) error) (pgx.Tx, error) {
	if d, travels := db.(*trip.DB); travels {
		return d.Hold(ctx, locks, reads)
	}
	tx, err := db.Begin(ctx)
	if err != nil {
		return nil, err
	}
	for _, lock := range locks {
		if err = lock.Run(ctx, tx); err != nil {
			break
		}
	}
	if err == nil {
		err = atOnce(ctx, tx, reads(tx)...)
	}
	if err != nil {
		_ = tx.Rollback(context.WithoutCancel(ctx))
		return nil, err
	}
	return tx, nil
}

// holdingHousehold is hold's lock on a household, against every other change
// of who lives in it.
func holdingHousehold(groupID uuid.UUID) trip.Statement {
	return trip.Statement{SQL: `SELECT 1 FROM groups WHERE id = $1 FOR UPDATE`, Args: []any{groupID}}
}
