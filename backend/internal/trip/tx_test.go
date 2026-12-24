package trip_test

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/scaledata"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// notes is a table of its own for one test.
func notes(t *testing.T, db *trip.DB) string {
	t.Helper()
	ctx := context.Background()
	name := "trip_notes_" + t.Name()
	_, err := db.Exec(ctx, "DROP TABLE IF EXISTS "+name)
	require.NoError(t, err)
	_, err = db.Exec(ctx, "CREATE TABLE "+name+" (n int PRIMARY KEY)")
	require.NoError(t, err)
	t.Cleanup(func() { _, _ = db.Exec(ctx, "DROP TABLE IF EXISTS "+name) })
	return name
}

func count(t *testing.T, db *trip.DB, table string) (n int) {
	t.Helper()
	require.NoError(t, db.QueryRow(context.Background(), "SELECT count(*) FROM "+table).Scan(&n))
	return n
}

func TestATransactionStartsAndEndsWithItsStatements(t *testing.T) {
	db, wire := far(t)
	ctx := context.Background()
	table := notes(t, db)
	insert := "INSERT INTO " + table + " VALUES ($1)"
	write := func(n int) {
		tx, err := db.Begin(ctx)
		require.NoError(t, err)
		defer func() { _ = tx.Rollback(ctx) }()
		var last int
		require.NoError(t, tx.QueryRow(ctx, "SELECT coalesce(max(n), 0) FROM "+table).Scan(&last))
		require.NoError(t, trip.Finish(ctx, tx, trip.Statement{SQL: insert, Args: []any{n}}, trip.Statement{SQL: insert, Args: []any{n + 1}}))
	}
	write(1) // prepares the statements
	wire.Reset()
	write(3)
	require.Equal(t, 2, wire.Count().Flights)
	require.Equal(t, 4, count(t, db, table))

	wire.Reset()
	tx, err := db.Begin(ctx)
	require.NoError(t, err)
	require.NoError(t, tx.Rollback(ctx))
	tx, err = db.Begin(ctx)
	require.NoError(t, err)
	require.NoError(t, tx.Commit(ctx))
	require.ErrorIs(t, tx.Commit(ctx), pgx.ErrTxClosed)
	_, err = tx.Exec(ctx, insert, 9)
	require.ErrorIs(t, err, pgx.ErrTxClosed)
	require.Equal(t, scaledata.Trips{}, wire.Count(), "nothing was asked")
}

func TestATransactionThatFailsSavesNothing(t *testing.T) {
	db, _ := far(t)
	ctx := context.Background()
	table := notes(t, db)
	insert := "INSERT INTO " + table + " VALUES ($1)"
	var said *pgconn.PgError

	// In its first statement, in one in the middle, in the last ones.
	for _, at := range []int{0, 1, 2} {
		tx, err := db.Begin(ctx)
		require.NoError(t, err)
		err = nil
		for i := 0; i < 2 && err == nil; i++ {
			_, err = tx.Exec(ctx, insert, map[bool]any{true: nil, false: i}[i == at])
		}
		if at == 2 {
			require.NoError(t, err)
			err = trip.Finish(ctx, tx, trip.Statement{SQL: insert, Args: []any{5}}, trip.Statement{SQL: insert, Args: []any{nil}})
		}
		require.ErrorAs(t, err, &said, "statement %d", at)
		require.NoError(t, tx.Rollback(ctx))
		require.Zero(t, count(t, db, table))
	}

	// Committing one that failed is no success.
	tx, err := db.Begin(ctx)
	require.NoError(t, err)
	_, err = tx.Exec(ctx, insert, nil)
	require.Error(t, err)
	require.ErrorIs(t, tx.Commit(ctx), pgx.ErrTxCommitRollback)
	require.Zero(t, count(t, db, table))
}

func TestLaterWritesGoWithTheNextStatement(t *testing.T) {
	db, wire := far(t)
	ctx := context.Background()
	table := notes(t, db)
	insert := "INSERT INTO " + table + " VALUES ($1)"
	add := func(n int) {
		tx, err := db.Begin(ctx)
		require.NoError(t, err)
		defer func() { _ = tx.Rollback(ctx) }()
		require.NoError(t, trip.Later(ctx, tx, insert, n))
		b := &pgx.Batch{}
		b.Queue("SELECT count(*) FROM "+table+" WHERE n = $1", n)
		b.Queue(insert, n+1)
		results := tx.SendBatch(ctx, b)
		var seen int
		require.NoError(t, results.QueryRow().Scan(&seen))
		require.Equal(t, 1, seen, "it is there for what follows")
		require.NoError(t, results.Close())
		require.NoError(t, trip.Later(ctx, tx, insert, n+2))
		require.NoError(t, tx.Commit(ctx))
	}
	add(1)
	wire.Reset()
	add(4)
	require.Equal(t, 2, wire.Count().Flights)
	require.Equal(t, 6, count(t, db, table))

	for i, last := range []func(tx pgx.Tx) error{
		func(tx pgx.Tx) error { return tx.Commit(ctx) },
		func(tx pgx.Tx) error { return tx.QueryRow(ctx, "SELECT 1").Scan(new(int)) },
		func(tx pgx.Tx) error {
			b := &pgx.Batch{}
			b.Queue("SELECT 1")
			return tx.SendBatch(ctx, b).Close()
		},
	} {
		tx, err := db.Begin(ctx)
		require.NoError(t, err)
		require.NoError(t, trip.Later(ctx, tx, insert, 1))
		var said *pgconn.PgError
		require.ErrorAs(t, last(tx), &said, "ending %d", i)
		require.Equal(t, "23505", said.Code)
		_ = tx.Rollback(ctx)
	}
	require.Equal(t, 6, count(t, db, table))
}

func TestSavepoints(t *testing.T) {
	db, _ := far(t)
	ctx := context.Background()
	table := notes(t, db)
	insert := "INSERT INTO " + table + " VALUES ($1)"
	tx, err := db.Begin(ctx)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback(ctx) }()

	try := func(n any, keep bool) {
		inner, err := tx.Begin(ctx)
		require.NoError(t, err)
		_, err = inner.Exec(ctx, insert, n)
		if n == nil {
			require.Error(t, err)
		} else {
			require.NoError(t, err)
		}
		if keep {
			require.NoError(t, inner.Commit(ctx))
		} else {
			require.NoError(t, inner.Rollback(ctx))
		}
		require.ErrorIs(t, inner.Rollback(ctx), pgx.ErrTxClosed)
	}
	try(1, true)
	try(2, false)
	try(nil, false)
	empty, err := tx.Begin(ctx)
	require.NoError(t, err)
	require.NoError(t, empty.Commit(ctx))
	try(3, true)
	require.NoError(t, tx.Commit(ctx))
	require.Equal(t, 2, count(t, db, table))
}

func TestCopyAndBatchInATransaction(t *testing.T) {
	db, _ := far(t)
	ctx := context.Background()
	table := notes(t, db)
	tx, err := db.Begin(ctx)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback(ctx) }()
	_, err = tx.CopyFrom(ctx, pgx.Identifier{table}, []string{"n"}, pgx.CopyFromRows([][]any{{1}, {2}}))
	require.ErrorContains(t, err, "does not exist", "the name is written as it is")
	require.NoError(t, tx.Rollback(ctx))

	tx, err = db.Begin(ctx)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback(ctx) }()
	b := &pgx.Batch{}
	b.Queue("INSERT INTO "+table+" VALUES ($1)", 1)
	b.Queue("INSERT INTO "+table+" VALUES ($1)", 2)
	require.NoError(t, tx.SendBatch(ctx, b).Close())
	require.Zero(t, count(t, db, table), "not before it is committed")
	require.NoError(t, tx.Commit(ctx))
	require.Equal(t, 2, count(t, db, table))
}

func TestUnhurriedWritesDoNotWaitForTheDisk(t *testing.T) {
	db, wire := far(t)
	ctx := trip.Unhurried(context.Background())
	table := notes(t, db)
	insert := "INSERT INTO " + table + " VALUES ($1) RETURNING current_setting('synchronous_commit')"
	var in, out string
	require.NoError(t, db.QueryRow(ctx, insert, 1).Scan(&in))
	wire.Reset()
	require.NoError(t, db.QueryRow(ctx, insert, 2).Scan(&in))
	require.Equal(t, 1, wire.Count().Flights)
	require.NoError(t, db.QueryRow(context.Background(), insert, 3).Scan(&out))
	require.Equal(t, []string{"off", "on"}, []string{in, out}, "and it stays with the one who asked")
	tag, err := db.Exec(ctx, "DELETE FROM "+table)
	require.NoError(t, err)
	require.EqualValues(t, 3, tag.RowsAffected())
	tx, err := db.Begin(ctx)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback(ctx) }()
	require.NoError(t, tx.QueryRow(ctx, "SELECT current_setting('synchronous_commit')").Scan(&in))
	require.Equal(t, "off", in)
}
