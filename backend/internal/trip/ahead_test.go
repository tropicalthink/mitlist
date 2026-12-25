package trip_test

import (
	"context"
	"errors"
	"testing"

	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/trip"
)

// A change sent with everything it depends on: saved in one round trip when
// all of it holds, and not at all when anything does not. A write that went
// along is asked again by itself then.
func TestAChangeTravelsWithItsChecks(t *testing.T) {
	db, wire := far(t)
	bg := context.Background()
	_, err := db.Pool().Exec(bg, "DROP TABLE IF EXISTS trip_ahead; CREATE TABLE trip_ahead (what text PRIMARY KEY, n int)")
	require.NoError(t, err)
	t.Cleanup(func() { _, _ = db.Pool().Exec(bg, "DROP TABLE trip_ahead") })
	no := errors.New("refused")

	put := func(what string, n int) trip.Statement {
		return trip.Statement{SQL: "INSERT INTO trip_ahead VALUES ($1, $2)", Args: []any{what, n}}
	}
	// ask is one request: its session's check and its key travel with it.
	ask := func(session, proof bool, change ...trip.Statement) (saved, permitted error, claimed string) {
		ctx, end := trip.Start(bg)
		defer end()
		var stands bool
		checked := trip.Beside(ctx, func(ctx context.Context) {
			_ = db.QueryRow(ctx, "SELECT $1::bool", session).Scan(&stands)
		})
		var claimErr error
		claim := trip.Beside(ctx, func(ctx context.Context) {
			claimErr = db.WriteRowOr(ctx, "INSERT INTO trip_ahead VALUES ('key', $1) RETURNING 'with it'",
				"INSERT INTO trip_ahead VALUES ('key', $1) RETURNING 'alone'", 1).Scan(&claimed)
		})
		ctx = trip.WritesAfter(ctx, func(ctx context.Context) error {
			if checked(ctx); !stands {
				return no
			}
			return nil
		}, func() []trip.Statement {
			if !proof {
				return nil
			}
			return []trip.Statement{trip.Check(no, "$1::bool", session)}
		})
		saved = db.Ahead(ctx, change...)
		permitted = trip.Permitted(ctx)
		claim(ctx)
		require.NoError(t, claimErr)
		return saved, permitted, claimed
	}
	rows := func() (names []string) {
		r, err := db.Pool().Query(bg, "SELECT what FROM trip_ahead ORDER BY what")
		require.NoError(t, err)
		names, err = pgx.CollectRows(r, pgx.RowTo[string])
		require.NoError(t, err)
		_, err = db.Pool().Exec(bg, "TRUNCATE trip_ahead")
		require.NoError(t, err)
		return names
	}

	for i := range 2 { // the first prepares the statements
		wire.Reset()
		saved, permitted, claimed := ask(true, true, put("milk", 1), put("eggs", 2))
		require.NoError(t, saved)
		require.NoError(t, permitted)
		assert.Equal(t, "with it", claimed)
		if i == 1 {
			assert.Equal(t, 1, wire.Count().Deep)
		}
		assert.Equal(t, []string{"eggs", "key", "milk"}, rows())
	}

	for name, refused := range map[string][]trip.Statement{
		"a check":         {trip.Check(no, "false"), put("milk", 1)},
		"after the write": {put("milk", 1), trip.Check(no, "false")},
		"nothing changed": {put("milk", 1), trip.Some(no, "DELETE FROM trip_ahead WHERE what = 'bread'")},
		"too few rows":    {put("milk", 1), trip.Exactly(no, 2, func(pgx.Rows) error { return nil }, "SELECT what FROM trip_ahead WHERE what = 'milk'")},
		"no row at all":   {trip.Exactly(no, 1, func(pgx.Rows) error { return nil }, "UPDATE trip_ahead SET n = 3 WHERE what = 'milk' RETURNING n"), put("milk", 1)},
		"an error":        {put("milk", 1), put("milk", 1)},
	} {
		saved, permitted, claimed := ask(true, true, refused...)
		assert.ErrorIs(t, saved, trip.ErrWaits, name)
		assert.NoError(t, permitted, name)
		assert.Equal(t, "alone", claimed, name)
		assert.Equal(t, []string{"key"}, rows(), name)
	}

	saved, permitted, _ := ask(false, true, put("milk", 1))
	require.ErrorIs(t, saved, trip.ErrWaits)
	require.ErrorIs(t, permitted, no)
	assert.Equal(t, []string{"key"}, rows())

	saved, _, _ = ask(true, false, put("milk", 1))
	require.ErrorIs(t, saved, trip.ErrWaits, "without a proof it waits")
	assert.Equal(t, []string{"key"}, rows())

	require.ErrorIs(t, db.Ahead(bg, put("milk", 1)), trip.ErrWaits, "outside a request")
}

// A change whose answer cannot be read is saved all the same, and nobody is
// told that it was not.
func TestAChangeSavedButNotReadIsNoErrWaits(t *testing.T) {
	db, _ := far(t)
	ctx, end := trip.Start(context.Background())
	defer end()
	ctx = trip.WritesAfter(ctx, func(context.Context) error { return nil },
		func() []trip.Statement { return []trip.Statement{trip.Check(nil, "true")} })
	var n int
	err := db.Ahead(ctx, trip.Statement{SQL: "SELECT 'words'", Scan: func(row pgx.Row) error { return row.Scan(&n) }})
	require.Error(t, err)
	require.NotErrorIs(t, err, trip.ErrWaits)
}
