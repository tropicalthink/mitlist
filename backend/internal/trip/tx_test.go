package trip_test

import (
	"context"
	"errors"
	"testing"
	"time"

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
	// What everyone else gets is the server's own setting: "on" unless
	// someone turned it off for the whole server, as CI does for speed.
	var in, out, usual string
	require.NoError(t, db.QueryRow(context.Background(), "SELECT current_setting('synchronous_commit')").Scan(&usual))
	require.NoError(t, db.QueryRow(ctx, insert, 1).Scan(&in))
	wire.Reset()
	require.NoError(t, db.QueryRow(ctx, insert, 2).Scan(&in))
	require.Equal(t, 1, wire.Count().Flights)
	require.NoError(t, db.QueryRow(context.Background(), insert, 3).Scan(&out))
	require.Equal(t, []string{"off", usual}, []string{in, out}, "and it stays with the one who asked")
	tag, err := db.Exec(ctx, "DELETE FROM "+table)
	require.NoError(t, err)
	require.EqualValues(t, 3, tag.RowsAffected())
	tx, err := db.Begin(ctx)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback(ctx) }()
	require.NoError(t, tx.QueryRow(ctx, "SELECT current_setting('synchronous_commit')").Scan(&in))
	require.Equal(t, "off", in)
}

func TestWhatIsSavedInOneTripIsSavedOrRefusedAsAWhole(t *testing.T) {
	db, wire := far(t)
	ctx := context.Background()
	table := notes(t, db)
	gone, none := errors.New("gone"), errors.New("none")
	insert := func(n int) trip.Statement {
		return trip.Statement{SQL: "INSERT INTO " + table + " VALUES ($1)", Args: []any{n}}
	}
	there := func(n int) trip.Statement {
		return trip.Check(gone, "EXISTS (SELECT 1 FROM "+table+" WHERE n = $1)", n)
	}
	change := func(n int) trip.Statement {
		return trip.Some(none, "UPDATE "+table+" SET n = n WHERE n = $1", n)
	}
	var read int
	reading := insert(3)
	reading.SQL += " RETURNING n * 10"
	reading.Scan = func(row pgx.Row) error { return row.Scan(&read) }

	require.NoError(t, trip.Save(ctx, db, insert(1), there(1), change(1)))
	wire.Reset()
	require.NoError(t, trip.Save(ctx, db, insert(2), there(2), change(2)))
	require.Equal(t, 1, wire.Count().Flights)
	require.NoError(t, trip.Save(ctx, db, reading))
	require.Equal(t, 30, read)
	require.Equal(t, 3, count(t, db, table))

	require.ErrorIs(t, trip.Save(ctx, db, insert(4), there(99), insert(5)), gone)
	require.ErrorIs(t, trip.Save(ctx, db, insert(4), change(99), insert(5)), none)
	err := trip.Save(ctx, db, insert(4), there(4), insert(1))
	require.Error(t, err, "a taken key")
	require.NotErrorIs(t, err, gone)
	require.Equal(t, 3, count(t, db, table), "nothing of what was refused is there")

	// Owed, the next statement or the commit tells.
	tx, err := db.Begin(ctx)
	require.NoError(t, err)
	require.NoError(t, trip.Owe(ctx, tx, insert(4), there(99)))
	require.ErrorIs(t, tx.QueryRow(ctx, "SELECT 1").Scan(&read), gone)
	require.NoError(t, tx.Rollback(ctx))
	tx, err = db.Begin(ctx)
	require.NoError(t, err)
	require.NoError(t, trip.Owe(ctx, tx, insert(4), change(99)))
	require.ErrorIs(t, tx.Commit(ctx), none)
	require.NoError(t, tx.Rollback(ctx))
	require.Equal(t, 3, count(t, db, table))

	// The same on a transaction that is not a DB's.
	plain, err := db.Pool().Begin(ctx)
	require.NoError(t, err)
	require.ErrorIs(t, trip.Finish(ctx, plain, insert(4), there(99)), gone)
	require.NoError(t, plain.Rollback(ctx))
}

func TestReadsTravelTogetherWithinATransaction(t *testing.T) {
	db, wire := far(t)
	ctx := context.Background()
	table := notes(t, db)
	_, err := db.Exec(ctx, "INSERT INTO "+table+" VALUES (1), (2)")
	require.NoError(t, err)
	run := func() {
		tx, err := db.Begin(ctx)
		require.NoError(t, err)
		defer func() { _ = tx.Rollback(ctx) }()
		var a, b, c int
		require.NoError(t, trip.Later(ctx, tx, "INSERT INTO "+table+" VALUES (3)"))
		require.NoError(t, trip.TogetherIn(ctx, tx,
			func(ctx context.Context) error {
				return tx.QueryRow(ctx, "SELECT n FROM "+table+" WHERE n = 1 FOR UPDATE").Scan(&a)
			},
			func(ctx context.Context) error {
				return tx.QueryRow(ctx, "SELECT count(*) FROM "+table).Scan(&b)
			},
			func(ctx context.Context) error { return tx.QueryRow(ctx, "SELECT 7").Scan(&c) }))
		require.Equal(t, []int{1, 3, 7}, []int{a, b, c}, "and see what the transaction wrote")
	}
	run()
	wire.Reset()
	run()
	require.Equal(t, 2, wire.Count().Flights, "the reads, the rollback")

	// The caller hears what broke it, not what the others were told.
	tx, err := db.Begin(ctx)
	require.NoError(t, err)
	var n int
	err = trip.TogetherIn(ctx, tx,
		func(ctx context.Context) error { return tx.QueryRow(ctx, "SELECT 1").Scan(&n) },
		func(ctx context.Context) error { return tx.QueryRow(ctx, "SELECT 1 / 0").Scan(&n) },
		func(ctx context.Context) error { return tx.QueryRow(ctx, "SELECT 1").Scan(&n) })
	var said *pgconn.PgError
	require.ErrorAs(t, err, &said)
	require.NoError(t, tx.Rollback(ctx))
	require.Equal(t, 2, count(t, db, table))
}

// What decides a change is read with the household held, in one trip; the
// change waits for the permit, and refused, nothing is saved.
func TestHoldReadsAtOnceAndWritesOnlyWhenAllowed(t *testing.T) {
	db, wire := far(t)
	ctx := context.Background()
	table := notes(t, db)
	_, err := db.Exec(ctx, "INSERT INTO "+table+" VALUES (1), (2)")
	require.NoError(t, err)
	change := func(ctx context.Context) (seen int, err error) {
		var nested int
		tx, err := db.Hold(ctx, []trip.Statement{{SQL: "SELECT 1 FROM " + table + " WHERE n = $1 FOR UPDATE", Args: []any{1}}},
			func(tx pgx.Tx) []func(context.Context) error {
				return []func(context.Context) error{
					func(ctx context.Context) error {
						return tx.QueryRow(ctx, "SELECT count(*) FROM "+table).Scan(&seen)
					},
					func(ctx context.Context) error {
						return trip.TogetherIn(ctx, tx,
							func(ctx context.Context) error { return tx.QueryRow(ctx, "SELECT 5").Scan(&nested) },
							func(ctx context.Context) error { return tx.QueryRow(ctx, "SELECT 6").Scan(new(int)) })
					},
				}
			})
		if err != nil {
			return seen, err
		}
		defer func() { _ = tx.Rollback(ctx) }()
		return seen, trip.Finish(ctx, tx, trip.Statement{SQL: "INSERT INTO " + table + " VALUES ($1)", Args: []any{seen + 1}})
	}
	_, err = change(ctx)
	require.NoError(t, err)
	wire.Reset()
	seen, err := change(ctx)
	require.NoError(t, err)
	require.Equal(t, 3, seen)
	require.Equal(t, 2, wire.Count().Flights, "what decides, the change")

	no := errors.New("no")
	asked := make(chan struct{})
	refused := trip.WritesAfter(ctx, func(context.Context) error { <-asked; return no }, nil)
	done := make(chan error, 1)
	go func() { _, err := change(refused); done <- err }()
	select {
	case err := <-done:
		t.Fatalf("it did not wait for the permit: %v", err)
	case <-time.After(50 * time.Millisecond):
	}
	close(asked)
	require.ErrorIs(t, <-done, no)
	require.Equal(t, 4, count(t, db, table))

	// A read that fails ends it, and lets go of what it held.
	_, err = db.Hold(ctx, []trip.Statement{{SQL: "SELECT 1 FROM " + table + " FOR UPDATE"}}, func(tx pgx.Tx) []func(context.Context) error {
		return []func(context.Context) error{func(ctx context.Context) error { return tx.QueryRow(ctx, "SELECT 1 / 0").Scan(new(int)) }}
	})
	require.Error(t, err)
	_, err = db.Exec(ctx, "DELETE FROM "+table)
	require.NoError(t, err)
}
