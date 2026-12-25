package trip_test

import (
	"context"
	"errors"
	"fmt"
	"math/rand"
	"net/url"
	"os"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/scaledata"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// far is a database 4 ms away, and the wire that counts the way to it.
func far(t *testing.T) (*trip.DB, *scaledata.Wire) {
	t.Helper()
	raw := os.Getenv("TEST_DATABASE_URL")
	if raw == "" {
		raw = "postgres://mitlist:mitlist@localhost:5432/mitlist_test?sslmode=disable"
	}
	u, err := url.Parse(raw)
	require.NoError(t, err)
	wire, err := scaledata.NewWire(u.Host, 2*time.Millisecond)
	require.NoError(t, err)
	u.Host = wire.Addr()
	pool, err := pgxpool.New(context.Background(), u.String())
	require.NoError(t, err)
	if err := pool.Ping(context.Background()); err != nil {
		if os.Getenv("CI") != "" {
			t.Fatalf("test database unavailable in CI: %v", err)
		}
		t.Skipf("test database unavailable: %v", err)
	}
	t.Cleanup(func() { wire.Close(); pool.Close() })
	return trip.New(pool), wire
}

func number(db *trip.DB, n int, into *int) func(context.Context) error {
	return func(ctx context.Context) error { return db.QueryRow(ctx, "SELECT $1::int", n).Scan(into) }
}

func rowsOf(ctx context.Context, db *trip.DB, n int) ([]int, error) {
	rows, err := db.Query(ctx, "SELECT i FROM generate_series(1, $1::int) i", n)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[int])
}

func TestQueriesThatDoNotWaitForEachOtherTakeOneRoundTrip(t *testing.T) {
	db, wire := far(t)
	ctx := context.Background()
	var a, b, c int
	var many []int
	read := func() {
		require.NoError(t, trip.Together(ctx,
			number(db, 1, &a),
			func(ctx context.Context) (err error) { many, err = rowsOf(ctx, db, 1000); return err },
			func(ctx context.Context) error {
				if err := db.QueryRow(ctx, "SELECT 2::int").Scan(&b); err != nil {
					return err
				}
				return db.QueryRow(ctx, "SELECT $1::int + 1", b).Scan(&c)
			}))
	}
	read() // prepares the statements
	wire.Reset()
	read()
	require.Equal(t, []int{1, 2, 3, 1000}, []int{a, b, c, len(many)})
	require.Equal(t, 2, wire.Count().Deep, "as many round trips as the longest chain")
	require.Equal(t, 2, wire.Count().Flights)
}

func TestNestedTogetherTravelsWithTheRest(t *testing.T) {
	db, wire := far(t)
	var a, b, c, d int
	read := func() {
		ctx, end := trip.Start(context.Background())
		defer end()
		wait := trip.Beside(ctx, func(ctx context.Context) { _ = number(db, 4, &d)(ctx) })
		require.NoError(t, trip.Together(ctx, number(db, 1, &a), func(ctx context.Context) error {
			return trip.Together(ctx, number(db, 2, &b), number(db, 3, &c))
		}))
		wait(ctx)
	}
	read()
	wire.Reset()
	read()
	require.Equal(t, []int{1, 2, 3, 4}, []int{a, b, c, d})
	require.Equal(t, 1, wire.Count().Flights)
}

func TestWaitingForWhatRunsBesideSendsIt(t *testing.T) {
	db, _ := far(t)
	ctx, end := trip.Start(context.Background())
	var a int
	wait := trip.Beside(ctx, func(ctx context.Context) { _ = number(db, 7, &a)(ctx) })
	wait(ctx) // the request itself asks nothing
	require.Equal(t, 7, a)
	end()
	// Work that outlives the request asks on its own.
	require.NoError(t, number(db, 8, &a)(context.WithoutCancel(ctx)))
	require.Equal(t, 8, a)
}

func TestEachFunctionHearsOnlyItsOwnError(t *testing.T) {
	db, _ := far(t)
	var a, b int
	var broke, badRow error
	err := trip.Together(context.Background(),
		number(db, 1, &a),
		func(ctx context.Context) error {
			broke = db.QueryRow(ctx, "SELECT 1/$1::int", 0).Scan(new(int))
			return broke
		},
		func(ctx context.Context) error {
			_, badRow = rowsOf(ctx, db, 3)
			return badRow
		},
		func(ctx context.Context) error {
			// Fails after its first rows.
			rows, _ := db.Query(ctx, "SELECT 10/(3-i) FROM generate_series(1, 5) i")
			_, err := pgx.CollectRows(rows, pgx.RowTo[int])
			if err == nil {
				return errors.New("no error")
			}
			return nil
		},
		number(db, 2, &b))
	var said *pgconn.PgError
	require.ErrorAs(t, err, &said)
	require.Equal(t, "22012", said.Code)
	require.ErrorIs(t, err, broke)
	require.NoError(t, badRow)
	require.Equal(t, []int{1, 2}, []int{a, b})
	require.ErrorIs(t, db.QueryRow(context.Background(), "SELECT 1 WHERE false").Scan(&a), pgx.ErrNoRows)
	require.Zero(t, db.Pool().Stat().AcquiredConns())
}

func TestErrorsComeInTheOrderOfTheFunctions(t *testing.T) {
	first, second := errors.New("not a member"), errors.New("no such list")
	err := trip.Together(context.Background(),
		func(context.Context) error { time.Sleep(10 * time.Millisecond); return first },
		func(context.Context) error { return second })
	require.ErrorIs(t, err, first)
	require.ErrorContains(t, trip.Together(context.Background(), func(context.Context) error { panic("oh") }), "oh")
}

func TestALostConnectionIsToldToEveryone(t *testing.T) {
	db, wire := far(t)
	var a, b int
	require.NoError(t, trip.Together(context.Background(), number(db, 1, &a), number(db, 2, &b)))
	errs := make([]error, 2)
	slow := func(i int) func(context.Context) error {
		return func(ctx context.Context) error {
			errs[i] = db.QueryRow(ctx, "SELECT 1 FROM pg_sleep($1)", 0.3+float64(i)/1000).Scan(new(int))
			return errs[i]
		}
	}
	time.AfterFunc(100*time.Millisecond, wire.Cut)
	require.Error(t, trip.Together(context.Background(), slow(0), slow(1)))
	require.Error(t, errs[0])
	require.Error(t, errs[1])
	require.NoError(t, trip.Together(context.Background(), number(db, 1, &a), number(db, 2, &b)))
}

func TestAFunctionThatLeavesItsRowsUnreadHoldsNobodyUp(t *testing.T) {
	db, _ := far(t)
	var a, b int
	require.Error(t, trip.Together(context.Background(),
		func(ctx context.Context) error {
			rows, err := db.Query(ctx, "SELECT generate_series(1, 100000)")
			if err != nil {
				return err
			}
			rows.Next()
			// Asking with rows still open works, as it does on the pool.
			if err := db.QueryRow(ctx, "SELECT 5::int").Scan(&a); err != nil {
				return err
			}
			panic("left it open")
		},
		number(db, 6, &b)))
	require.Equal(t, []int{5, 6}, []int{a, b})
	require.Zero(t, db.Pool().Stat().AcquiredConns())
}

func TestOneGivingUpLeavesTheOthersTheirAnswers(t *testing.T) {
	db, _ := far(t)
	var b int
	err := trip.Together(context.Background(),
		func(ctx context.Context) error {
			ctx, cancel := context.WithTimeout(ctx, 30*time.Millisecond)
			defer cancel()
			_ = db.QueryRow(ctx, "SELECT 1 FROM pg_sleep(0.1)").Scan(new(int))
			return nil
		},
		number(db, 6, &b))
	require.NoError(t, err)
	require.Equal(t, 6, b)
}

func TestAWriteTravelsWithReadsAndIsSavedWhenItAnswers(t *testing.T) {
	db, wire := far(t)
	ctx := context.Background()
	_, err := db.Exec(ctx, "DROP TABLE IF EXISTS trip_test; CREATE TABLE trip_test (n int PRIMARY KEY)", pgx.QueryExecModeSimpleProtocol)
	require.NoError(t, err)
	t.Cleanup(func() { _, _ = db.Exec(ctx, "DROP TABLE trip_test") })
	saved := func() (n int) {
		require.NoError(t, db.Pool().QueryRow(ctx, "SELECT count(*) FROM trip_test").Scan(&n))
		return n
	}
	add := func(n int) func(context.Context) error {
		return func(ctx context.Context) error {
			var back int
			if err := db.WriteRow(ctx, "INSERT INTO trip_test VALUES ($1) RETURNING n", n).Scan(&back); err != nil {
				return err
			}
			if got := saved(); got < 1 {
				return fmt.Errorf("answered before it was saved")
			}
			return nil
		}
	}
	var a int
	require.NoError(t, trip.Together(ctx, add(1), number(db, 1, &a)))
	require.Equal(t, 1, saved())
	wire.Reset()
	require.NoError(t, trip.Together(ctx, add(2), number(db, 1, &a)))
	require.Equal(t, 2, wire.Count().Flights, "one for both, one to look")

	// A read that fails takes the batch with it, not the write.
	fails := func(ctx context.Context) error { return db.QueryRow(ctx, "SELECT 1/0").Scan(&a) }
	require.Error(t, trip.Together(ctx, fails, add(3)))
	require.Equal(t, 3, saved())
	// A write that fails takes no read with it.
	require.ErrorContains(t, trip.Together(ctx, number(db, 4, &a), add(3)), "duplicate key")
	require.Equal(t, 4, a)
	// Two writes are saved each on its own.
	require.ErrorContains(t, trip.Together(ctx, add(3), add(5)), "duplicate key")
	require.Equal(t, 4, saved())
}

func TestWritesWaitForThePermitReadsDoNot(t *testing.T) {
	db, _ := far(t)
	no := errors.New("signed out")
	asked := make(chan struct{})
	ctx := trip.WritesAfter(context.Background(), func(context.Context) error { <-asked; return no }, nil)
	var a int
	require.NoError(t, number(db, 3, &a)(ctx))
	require.NoError(t, db.QueryRow(ctx, "WITH x AS (SELECT 4 AS n) SELECT n FROM x").Scan(&a))
	require.Equal(t, 4, a)
	close(asked)
	_, err := db.Exec(ctx, "SELECT 1")
	require.ErrorIs(t, err, no)
	_, err = db.Begin(ctx)
	require.ErrorIs(t, err, no)
	require.ErrorIs(t, db.QueryRow(ctx, "INSERT INTO users DEFAULT VALUES RETURNING id").Scan(&a), no)
	require.ErrorIs(t, db.QueryRow(ctx, " -- note\n WITH x AS (DELETE FROM users RETURNING id) SELECT id FROM x").Scan(&a), no)
}

// Any shape of functions, nested, failing, asking from goroutines of their
// own, gets the answers it would get alone, and nothing hangs or leaks.
func TestAnyShapeAnswersAsItWouldAlone(t *testing.T) {
	db, _ := far(t)
	var visit func(ctx context.Context, rng *rand.Rand, depth int) error
	visit = func(ctx context.Context, rng *rand.Rand, depth int) error {
		for range rng.Intn(3) + 1 {
			switch k := rng.Intn(6); {
			case k == 0 && depth < 3:
				fns := make([]func(context.Context) error, rng.Intn(4)+1)
				for i := range fns {
					seed := rng.Int63()
					fns[i] = func(ctx context.Context) error { return visit(ctx, rand.New(rand.NewSource(seed)), depth+1) }
				}
				if err := trip.Together(ctx, fns...); err != nil {
					return err
				}
			case k == 1:
				if err := db.QueryRow(ctx, "SELECT 1/0").Scan(new(int)); err == nil {
					return errors.New("1/0 answered")
				}
			case k == 2:
				var wg sync.WaitGroup
				errs := make([]error, 3)
				for i := range errs {
					wg.Go(func() { _, errs[i] = rowsOf(ctx, db, i) })
				}
				wg.Wait()
				if err := errors.Join(errs...); err != nil {
					return err
				}
			default:
				n := rng.Intn(50)
				got, err := rowsOf(ctx, db, n)
				if err != nil {
					return err
				}
				if len(got) != n {
					return fmt.Errorf("%d rows of %d", len(got), n)
				}
			}
		}
		return nil
	}
	var wg sync.WaitGroup
	for i := range 40 {
		wg.Go(func() {
			ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
			defer cancel()
			ctx, end := trip.Start(ctx)
			defer end()
			rng := rand.New(rand.NewSource(int64(i)))
			wait := trip.Beside(ctx, func(ctx context.Context) {
				if err := visit(ctx, rand.New(rand.NewSource(int64(i+1000))), 2); err != nil {
					t.Error(err)
				}
			})
			if err := visit(ctx, rng, 0); err != nil {
				t.Error(err)
			}
			wait(ctx)
		})
	}
	wg.Wait()
	require.Zero(t, db.Pool().Stat().AcquiredConns())
}
