package trip_test

import (
	"context"
	"errors"
	"fmt"
	"math/rand/v2"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/trip"
)

var errBroken = errors.New("broken")

func nothingMore() []trip.Statement { return nil }

func TestManyChangesAreOneTransactionInTheirOrder(t *testing.T) {
	db, wire := far(t)
	ctx := context.Background()
	table := notes(t, db)
	_, err := db.Exec(ctx, "ALTER TABLE "+table+" ADD COLUMN place serial")
	require.NoError(t, err)

	// Each reads a while, however long, and then writes twice.
	add := func(i int) func(context.Context) error {
		return func(ctx context.Context) error {
			for range rand.IntN(4) {
				var one int
				if err := db.QueryRow(ctx, "SELECT 1").Scan(&one); err != nil {
					return err
				}
				time.Sleep(time.Duration(rand.IntN(300)) * time.Microsecond)
			}
			err := trip.Together(ctx, func(ctx context.Context) error {
				var got int
				return db.QueryRow(ctx, "INSERT INTO "+table+" (n) VALUES ($1) RETURNING n", i).Scan(&got)
			})
			if err != nil {
				return err
			}
			_, err = db.Exec(ctx, "UPDATE "+table+" SET n = n WHERE n = $1", i)
			return err
		}
	}
	fns := make([]func(context.Context) error, 40)
	for i := range fns {
		fns[i] = add(i)
	}
	wire.Reset()
	require.NoError(t, db.AsOne(ctx, errBroken, func() []trip.Statement {
		return []trip.Statement{{SQL: "INSERT INTO " + table + " (n) VALUES ($1)", Args: []any{1000}}}
	}, fns...))
	require.Less(t, wire.Count().Flights, 40)

	rows, err := db.Query(ctx, "SELECT n FROM "+table+" ORDER BY place")
	require.NoError(t, err)
	got, err := pgx.CollectRows(rows, pgx.RowTo[int])
	require.NoError(t, err)
	require.Len(t, got, 41)
	for i, n := range got[:40] {
		require.Equal(t, i, n, "written in the functions' order")
	}

	// Changes that ask alike take what one takes: here a read, a write and
	// the commit.
	same := make([]func(context.Context) error, 100)
	for i := range same {
		same[i] = func(ctx context.Context) error {
			var n int
			if err := db.QueryRow(ctx, "SELECT count(*) FROM "+table+" WHERE n = $1", 100+i).Scan(&n); err != nil {
				return err
			}
			_, err := db.Exec(ctx, "INSERT INTO "+table+" (n) VALUES ($1)", 100+i)
			return err
		}
	}
	wire.Reset()
	require.NoError(t, db.AsOne(ctx, errBroken, nothingMore, same...))
	require.LessOrEqual(t, wire.Count().Flights, 4)
}

func TestManyChangesAreSavedAllOrNotAtAll(t *testing.T) {
	db, _ := far(t)
	table := notes(t, db)
	add := func(n int) func(context.Context) error {
		return func(ctx context.Context) error {
			_, err := db.Exec(ctx, "INSERT INTO "+table+" VALUES ($1)", n)
			return err
		}
	}
	mine := errors.New("mine")
	for name, bad := range map[string]func(context.Context) error{
		"a statement fails":   add(1),
		"a function fails":    func(context.Context) error { return mine },
		"a function panics":   func(context.Context) error { panic("oh") },
		"its own transaction": func(ctx context.Context) error { _, err := db.Begin(ctx); return err },
		"asks while reading": func(ctx context.Context) error {
			rows, err := db.Query(ctx, "SELECT generate_series(1, 3)")
			if err != nil {
				return err
			}
			defer rows.Close()
			rows.Next()
			return add(7)(ctx)
		},
	} {
		t.Run(name, func(t *testing.T) {
			told := make([]error, 3)
			hear := func(i int, fn func(context.Context) error) func(context.Context) error {
				return func(ctx context.Context) error { told[i] = fn(ctx); return told[i] }
			}
			after := func(ctx context.Context) error {
				if err := add(3)(ctx); err != nil {
					return err
				}
				return add(4)(ctx)
			}
			err := db.AsOne(context.Background(), errBroken, nothingMore, hear(0, add(1)), hear(1, bad), hear(2, after))
			require.Error(t, err)
			if name != "a function fails" && name != "a function panics" {
				require.NotErrorIs(t, err, errBroken, "the caller hears why")
				require.ErrorIs(t, told[1], errBroken)
				require.ErrorIs(t, told[2], errBroken)
			}
			require.Equal(t, 0, count(t, db, table))
		})
	}

	// What goes with the commit counts too.
	err := db.AsOne(context.Background(), errBroken, func() []trip.Statement {
		return []trip.Statement{{SQL: "INSERT INTO " + table + " VALUES (1)"}}
	}, add(1))
	require.Error(t, err)
	require.Equal(t, 0, count(t, db, table))

	// And a request that is over leaves the connection usable.
	ctx, cancel := context.WithCancel(context.Background())
	err = db.AsOne(ctx, errBroken, nothingMore, add(1), func(ctx context.Context) error {
		cancel()
		return add(2)(ctx)
	})
	require.Error(t, err)
	require.Equal(t, 0, count(t, db, table))
	for i := range 20 {
		require.NoError(t, add(100+i)(context.Background()), fmt.Sprint(i))
	}
}

func TestAnEmptyOneSavesNothing(t *testing.T) {
	db, wire := far(t)
	wire.Reset()
	require.NoError(t, db.AsOne(context.Background(), errBroken, nothingMore, func(context.Context) error { return nil }))
	require.Zero(t, wire.Count().Flights)
}
